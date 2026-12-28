import SwiftUI
import Usage

extension Limit {
    func suffix(_ mode: DisplayMode) -> String {
        mode == .used && remaining != nil ? "사용" : "남음"
    }

    func detail(_ mode: DisplayMode) -> String {
        // A remaining count without a total cannot be converted to usage.
        display(mode) + (remaining == nil && count != nil ? " 남음" : "")
    }
}

struct MenuValue: Equatable, Sendable {
    let agent: Agent
    let weekly: Bool
    let countdown: Bool
    let text: String
    let reset: String?
    let description: String

    init(_ agent: Agent, limit: Limit?, now: Date, mode: Limit.DisplayMode = .remaining, stale: Bool = false) {
        self.agent = agent
        weekly = limit?.period == .week
        reset = limit?.compactReset(at: now)
        countdown = limit?.isExhausted == true && reset != nil
        let marker = stale && limit != nil ? "*" : ""
        text = (countdown ? "소진" : limit?.display(mode) ?? "—") + marker
        var description = agent.rawValue + (weekly ? " 주간 " : " ") + text
        if let limit, !countdown { description += " " + limit.suffix(mode) }
        if reset != nil, let date = limit?.reset {
            description += " · " + Limit.timeUntil(date, from: now) + " 후 초기화"
        }
        self.description = description
    }
}

enum Source: String {
    case automatic = "자동 (OpenCodex 우선)"
    case direct = "기본 연결"
    case openCodex = "OpenCodex"
}

@MainActor
final class Dashboard: ObservableObject {
    private let defaults: UserDefaults
    @Published var selected: Agent? {
        didSet { defaults.set(selected?.rawValue, forKey: "selected") }
    }
    @Published var displayMode: Limit.DisplayMode {
        didSet { defaults.set(displayMode.rawValue, forKey: "displayMode") }
    }
    @Published var preferredPeriod: Limit.Period {
        didSet {
            defaults.set(preferredPeriod.rawValue, forKey: "preferredPeriod")
            if oldValue != preferredPeriod, missingClaudeFiveHours { query(.claude) }
        }
    }
    @Published private(set) var hidden: Set<Agent>
    var visibleAgents: [Agent] { Agent.allCases.filter { !hidden.contains($0) } }

    func setVisible(_ visible: Bool, for agent: Agent) {
        guard hidden.contains(agent) == visible else { return }
        if visible {
            hidden.remove(agent)
            if lastRefresh != nil { refreshAgent(agent) }
        } else {
            if selected == agent { selected = nil }
            hidden.insert(agent)
        }
        defaults.set(hidden.map(\.rawValue).sorted(), forKey: "hiddenAgents")
    }

    @Published var enabled = UserDefaults.standard.bool(forKey: "antigravity") {
        didSet { UserDefaults.standard.set(enabled, forKey: "antigravity") }
    }
    @Published var linked = false
    private var useClaudeStatus = false
    @Published var readings: [Agent: Reading] = [:]
    @Published var errors: [Agent: String] = [:]
    @Published var loading: Set<Agent> = []
    @Published var now = Date()
    @Published var linkFailed = false
    static let retentionOptions = [7, 30, 90]
    @Published var backupDays: Int {
        didSet { defaults.set(backupDays, forKey: "backupDays") }
    }
    @Published private(set) var backupNotice: String?
    @Published private(set) var command: URL?
    @Published private(set) var customLocation = UserDefaults.standard.url(forKey: "openCodexLocation")

    func locateOpenCodex() {
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: OpenCodexLocation.bundleID)
            .compactMap(\.bundleURL).first
        command = OpenCodexLocation.detect(runningApp: app, preferred: customLocation)
    }

    func setLocation(_ url: URL?) {
        customLocation = url
        UserDefaults.standard.set(url, forKey: "openCodexLocation")
        for agent in Agent.allCases where source(agent) != .direct {
            pools[agent] = nil
            pinned[agent] = nil
            readings[agent] = nil
            errors[agent] = nil
        }
        refresh()
    }
    @Published private(set) var pools: [Agent: [QuotaAccount]] = [:]
    @Published private(set) var pinned: [Agent: String] = [:]
    private(set) var decreased: [Agent: Set<String>] = [:]
    @Published private var sources: [Agent: Source] = Dictionary(uniqueKeysWithValues: Agent.allCases.map {
        let saved = UserDefaults.standard.string(forKey: "source.\($0.rawValue)") ?? ""
        return ($0, Source(rawValue: saved) ?? .automatic)
    })

    var needsLocation: Bool {
        command == nil && visibleAgents.contains {
            source($0) != .direct && errors[$0] != nil
        }
    }

    func source(_ agent: Agent) -> Source { sources[agent] ?? .direct }

    func changeSource(_ agent: Agent, to source: Source) {
        guard !loading.contains(agent), self.source(agent) != source else { return }
        if agent == .claude { useClaudeStatus = false }
        sources[agent] = source
        UserDefaults.standard.set(source.rawValue, forKey: "source.\(agent.rawValue)")
        pools[agent] = nil
        pinned[agent] = nil
        readings[agent] = nil
        errors[agent] = nil
        if source == .direct && agent == .claude { checkClaude() }
        else if source != .direct || agent != .gemini || enabled { query(agent) }
    }

    func account(_ agent: Agent, in accounts: [QuotaAccount]? = nil) -> QuotaAccount? {
        guard let accounts = accounts ?? pools[agent] else { return nil }
        return accounts.first { $0.id == pinned[agent] }
            ?? accounts.first { $0.recentUse != nil }
            ?? accounts.first(where: \.active)
            ?? (accounts.count == 1 ? accounts.first : nil)
    }

    func setAccounts(_ accounts: [QuotaAccount], for agent: Agent) {
        let previous = pools[agent] ?? []
        decreased[agent] = Set(accounts.filter { account in
            previous.contains { account.decreased(since: $0) }
        }.map(\.id))
        pools[agent] = accounts
        if accounts.count < 2 || !accounts.contains(where: { $0.id == pinned[agent] }) { pinned[agent] = nil }
        readings[agent] = Reading(account(agent)?.limits ?? [])
    }

    func pick(_ id: String?, for agent: Agent) {
        pinned[agent] = id
        readings[agent] = Reading(account(agent)?.limits ?? [], date: readings[agent]?.date ?? now)
    }

    private static let refreshInterval: TimeInterval = 300
    private var lastRefresh: Date?
    private var lastClaudeRetry = Date.distantPast
    private var missingClaudeFiveHours: Bool {
        preferredPeriod == .fiveHours && pools[.claude] != nil && primary(.claude)?.period == .week
    }

    init(start: Bool = true, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let days = defaults.integer(forKey: "backupDays")
        backupDays = Self.retentionOptions.contains(days) ? days : 30
        displayMode = Limit.DisplayMode(rawValue: defaults.string(forKey: "displayMode") ?? "") ?? .remaining
        preferredPeriod = Limit.Period(rawValue: defaults.string(forKey: "preferredPeriod") ?? "") ?? .fiveHours
        let disabled = Set((defaults.stringArray(forKey: "hiddenAgents") ?? []).compactMap(Agent.init(rawValue:)))
        hidden = disabled
        let saved = Agent(rawValue: defaults.string(forKey: "selected") ?? "")
        selected = saved.flatMap { disabled.contains($0) ? nil : $0 }
        guard start else { return }
        cleanBackups()
        refresh()
        Task { [weak self] in
            var lastCleanup = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard let self else { break }
                if Date().timeIntervalSince(lastCleanup) >= 86_400 {
                    cleanBackups()
                    lastCleanup = Date()
                }
                update()
            }
        }
    }

    func update(menuOpened: Bool = false) {
        let previous = now
        now = Date()
        guard let lastRefresh else { return }
        if now.timeIntervalSince(lastRefresh) >= Self.refreshInterval {
            refresh()
            return
        }
        checkClaude()
        if missingClaudeFiveHours,
           let reset = readings[.claude]?.limits.first(where: { $0.period == .fiveHours })?.reset,
           previous < reset, reset <= now {
            query(.claude)
        }
        guard menuOpened else { return }
        // An OpenCodex account switch or a new Claude session can precede the next poll.
        for (agent, accounts) in pools where accounts.count > 1 || (agent == .claude && missingClaudeFiveHours) {
            if now.timeIntervalSince(readings[agent]?.date ?? .distantPast) >= 5 {
                query(agent)
            }
        }
    }

    func limits(_ agent: Agent) -> [Limit] {
        readings[agent]?.active(at: now) ?? []
    }

    func primary(_ agent: Agent) -> Limit? {
        Limit.primary(in: limits(agent), preferring: preferredPeriod)
    }

    var menuValues: [MenuValue] {
        Agent.allCases.compactMap { agent in
            guard !hidden.contains(agent), selected == nil || selected == agent else { return nil }
            let limit = primary(agent)
            guard limit != nil || selected == agent else { return nil }
            return MenuValue(agent, limit: limit, now: now, mode: displayMode, stale: errors[agent] != nil)
        }
    }

    func checkClaude() {
        guard !hidden.contains(.claude) else { return }
        let link = ClaudeLink()
        linked = link.connected
        if source(.claude) == .direct || useClaudeStatus {
            readings[.claude] = linked ? link.read() : nil
        }
    }

    func toggleLink() {
        do {
            let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Capture")
            try ClaudeLink().configure(helper: helper, enable: !linked)
            backupNotice = nil
            checkClaude()
        } catch { linkFailed = true }
    }

    func cleanBackups(all: Bool = false) {
        let cutoff = all ? nil : Date().addingTimeInterval(-Double(backupDays) * 86_400)
        do {
            let count = try ClaudeLink().removeBackups(olderThan: cutoff)
            backupNotice = all ? (count == 0 ? "삭제할 백업이 없습니다." : "백업 \(count)개를 삭제했습니다.") : nil
        } catch {
            backupNotice = "백업을 정리하지 못했습니다. Headroom 폴더의 권한을 확인하세요."
        }
    }

    func refresh() {
        now = Date()
        lastRefresh = now
        locateOpenCodex()
        for agent in visibleAgents { refreshAgent(agent) }
    }

    private func refreshAgent(_ agent: Agent) {
        if agent == .claude {
            checkClaude()
            if source(agent) == .direct { return }
        }
        if agent == .gemini && source(agent) == .direct && !enabled { return }
        query(agent)
    }

    private func loadAccounts(_ agent: Agent, command: URL?) async throws -> [QuotaAccount] {
        func list(refresh: Bool) async throws -> [QuotaAccount] {
            try await Task.detached(priority: .utility) {
                try Client.accounts(agent, command: command, refresh: refresh)
            }.value
        }
        let accounts = try await list(refresh: false)
        // OpenCodex can evict the expired 5h window before its weekly cache expires.
        let checkedAt = Date()
        guard agent == .claude, !hidden.contains(agent), preferredPeriod == .fiveHours,
              checkedAt.timeIntervalSince(lastClaudeRetry) >= Self.refreshInterval,
              let selected = account(agent, in: accounts),
              Limit.primary(in: Reading(selected.limits).active(at: checkedAt))?.period == .week else { return accounts }
        lastClaudeRetry = checkedAt
        guard let fresh = try? await list(refresh: true) else { return accounts }
        if let current = account(agent, in: fresh), current.id == selected.id,
           !current.needsReauth, Reading(current.limits).active(at: Date()).isEmpty { return accounts }
        return fresh
    }

    func query(_ agent: Agent) {
        guard !hidden.contains(agent), loading.insert(agent).inserted else { return }
        let source = self.source(agent)
        if source != .direct && command == nil { locateOpenCodex() }
        let executable = command
        Task {
            defer {
                now = Date()
                loading.remove(agent)
            }
            if source != .direct {
                do {
                    let accounts = try await loadAccounts(agent, command: executable)
                    guard !hidden.contains(agent) else { return }
                    if agent == .claude { useClaudeStatus = false }
                    setAccounts(accounts, for: agent)
                    errors[agent] = nil
                    return
                } catch {
                    guard !hidden.contains(agent) else { return }
                    // Keep known pools and fixed displays on the same source after a failed read.
                    let connected = agent == .codex || (agent == .claude ? linked : enabled)
                    if source == .openCodex || pinned[agent] != nil || (pools[agent]?.count ?? 0) > 1 || !connected {
                        switch error {
                        case QueryError.empty: errors[agent] = "OpenCodex에 등록된 계정이 없습니다."
                        case QueryError.missing: errors[agent] = "설정에서 OpenCodex 앱이나 실행 파일을 선택하세요."
                        case QueryError.timeout: errors[agent] = "OpenCodex가 응답하지 않습니다. 다시 시도하세요."
                        default: errors[agent] = "OpenCodex를 실행하고 설정에서 연결을 확인하세요."
                        }
                        return
                    }
                }
            }
            if agent == .claude {
                useClaudeStatus = true
                pools[agent] = nil
                errors[agent] = nil
                checkClaude()
                return
            }
            do {
                let result = try await Task.detached(priority: .utility) { try Client.query(agent) }.value
                pools[agent] = nil
                readings[agent] = result
                errors[agent] = nil
            } catch QueryError.login {
                errors[agent] = agent == .codex ? "터미널에서 codex login을 실행하세요." : "터미널에서 agy를 실행해 로그인하세요."
                readings[agent] = nil
                if agent == .gemini { enabled = false }
            } catch QueryError.missing {
                if source == .automatic && executable == nil {
                    errors[agent] = "OpenCodex 위치 확인 필요"
                } else {
                    errors[agent] = agent == .codex ? "Codex CLI가 필요합니다." : "Antigravity CLI가 필요합니다."
                }
            } catch QueryError.empty {
                errors[agent] = "계정에서 확인할 수 있는 한도가 없습니다."
                readings[agent] = nil
            } catch QueryError.timeout {
                errors[agent] = "응답 시간이 초과되었습니다."
            } catch {
                errors[agent] = agent == .codex ? "Codex 로그인과 네트워크를 확인하세요." : "agy 로그인과 버전(1.5.22 이상)을 확인하세요."
            }
        }
    }
}

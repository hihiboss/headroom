import Combine
import SwiftUI
import Usage

extension Agent {
    // sRGB stops sampled from the product artwork.
    var fill: LinearGradient {
        let stops: [Int] = switch self {
        case .codex: [0x4046F7, 0x6479F8, 0xA8A3FA]
        case .claude: [0xD97757, 0xD97757]
        case .gemini: [0x389BFD, 0x44A4F3, 0x71C19D, 0xD2B75D, 0xFB654C]
        }
        let colors = stops.map { rgb in
            Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
        }
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }
}

// The menu host is reused. Forward changes only while the menu is visible.
@MainActor
final class MenuSession: ObservableObject {
    private var subscription: AnyCancellable?
    private(set) var placement: MenuPlacement?
    @Published private(set) var showsContent = true
    @Published var expanded = false

    func connect(_ model: Dashboard, at placement: MenuPlacement) {
        self.placement = placement
        subscription = model.objectWillChange.merge(with: Updates.shared.objectWillChange)
            .sink { [weak self] in self?.objectWillChange.send() }
        if expanded { expanded = false }
        // A quick reopen must also pick up changes made while disconnected.
        showsContent = true
    }

    func disconnect(updateView: Bool = true) {
        guard placement != nil else { return }
        // Stop the indicator and reset the scroll area without rebuilding the cards.
        if updateView { objectWillChange.send() }
        placement = nil
        subscription = nil
    }

    func unloadContent() {
        showsContent = false
    }
}

private final class AccountItem: NSMenuItem {
    private let choose: () -> Void

    init(_ title: String, selected: Bool, choose: @escaping () -> Void) {
        self.choose = choose
        super.init(title: title, action: #selector(selectAccount), keyEquivalent: "")
        target = self
        state = selected ? .on : .off
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func selectAccount() { choose() }
}

private struct MenuAnchor: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ view: NSView, context: Context) {}
}

// Recreating a SwiftUI Menu for each card leaves AppKit observation objects behind.
// Build the native menu only when the user asks to select an account.
private struct AccountButton: View {
    let title: String
    let pinned: Bool
    let menu: () -> NSMenu
    @State private var anchor = NSView()

    var body: some View {
        Button {
            menu().popUp(positioning: nil, at: NSPoint(x: 0, y: -2), in: anchor)
        } label: {
            HStack(spacing: 4) {
                Label(title, systemImage: pinned ? "pin" : "person.2")
                    .lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .frame(maxWidth: .infinity).frame(height: 14)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).font(.system(size: 11, weight: .medium))
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
        .background(MenuAnchor(view: anchor).allowsHitTesting(false))
        .accessibilityLabel(title)
        .accessibilityHint("표시할 계정 선택")
        .help("Headroom에 표시할 계정만 바뀝니다. OpenCodex 선택과 기존 대화에서 사용하는 계정은 다를 수 있습니다.")
    }
}

// Keep one indicator so refreshes do not repeatedly install native observers.
private struct RefreshIndicator: NSViewRepresentable {
    let busy: Bool

    func makeNSView(context: Context) -> NSProgressIndicator {
        let indicator = NSProgressIndicator()
        indicator.style = .spinning
        indicator.controlSize = .small
        indicator.isDisplayedWhenStopped = false
        return indicator
    }

    func updateNSView(_ indicator: NSProgressIndicator, context: Context) {
        if busy { indicator.startAnimation(nil) }
        else { indicator.stopAnimation(nil) }
    }
}

// Keep the native refresh and settings buttons and scroll view mounted. Recreating
// them on each open leaves AppKit observers behind.
struct Panel: View {
    let model: Dashboard
    private let updates = Updates.shared
    @ObservedObject var session = MenuSession()
    var maxHeight: CGFloat = 720
    var dismiss: () -> Void = {}
    let openSettings: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if session.showsContent {
                    HeadroomIcon(size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Headroom").font(.system(size: 19, weight: .bold, design: .rounded))
                        Text("Know how much AI you have left.").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button { model.refresh() } label: {
                    ZStack {
                        Image(systemName: "arrow.clockwise").opacity(model.loading.isEmpty ? 1 : 0)
                        RefreshIndicator(busy: session.placement != nil && !model.loading.isEmpty)
                            .frame(width: 16, height: 16)
                    }.frame(width: 26, height: 26)
                }
                .buttonStyle(.borderless).disabled(!model.loading.isEmpty)
                .keyboardShortcut("r").help("새로고침 (⌘R)").accessibilityLabel("새로고침")
                Button(action: dismiss) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 17))
                        .symbolRenderingMode(.hierarchical).frame(width: 24, height: 26)
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .keyboardShortcut(.cancelAction).help("닫기 (Esc)").accessibilityLabel("닫기")
            }
            .padding(.horizontal, 17).padding(.vertical, 14)
            .fixedSize(horizontal: false, vertical: true)
            ScrollView { if session.showsContent { cards } }
                .scrollBounceBehavior(.basedOnSize)
            HStack(spacing: 8) {
                Button { openSettings() } label: {
                    Label("설정", systemImage: "gearshape")
                }
                .buttonStyle(.borderless).foregroundStyle(.primary)
                .keyboardShortcut(",").help("설정 (⌘,)")
                Spacer()
                if session.showsContent {
                    if let version = updates.availableVersion {
                        Button {
                            dismiss()
                            updates.check()
                        } label: {
                            Label("v\(version) 업데이트", systemImage: "arrow.down.circle.fill")
                                .foregroundStyle(Color.accentColor).lineLimit(1)
                        }
                    } else if !model.visibleAgents.isEmpty {
                        Text("5분마다 자동 조회").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Divider().frame(height: 12)
                    Button { NSApp.terminate(nil) } label: {
                        Image(systemName: "power").frame(width: 18, height: 18)
                    }
                    .keyboardShortcut("q").help("Headroom 종료 (⌘Q)").accessibilityLabel("Headroom 종료")
                }
            }
            .font(.system(size: 12, weight: .medium)).buttonStyle(.plain)
            .padding(.horizontal, 20).padding(.vertical, 14)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 374).frame(maxHeight: session.placement?.maximumHeight ?? maxHeight)
        .background(scheme == .dark ? Color(white: 0.125) : Color(red: 0.946, green: 0.956, blue: 0.965))
    }

    private var cards: some View {
        VStack(spacing: 9) {
            if model.visibleAgents.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "eye.slash").font(.title2).foregroundStyle(.secondary)
                    Text("표시 중인 에이전트가 없습니다.").font(.headline)
                    Button("설정에서 선택…", action: openSettings).controlSize(.small)
                }.frame(maxWidth: .infinity).padding(.vertical, 20)
            }
            if model.needsLocation {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("OpenCodex 위치를 확인하세요.").font(.callout)
                    Spacer()
                    Button("설정 열기") { openSettings() }.controlSize(.small)
                }.padding(12).background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
            }
            ForEach(model.visibleAgents, id: \.self) { agent in
                card(agent)
            }
        }.padding(.horizontal, 12)
    }

    private var cardBackground: Color { scheme == .dark ? Color(white: 0.18) : .white }

    private func card(_ agent: Agent) -> some View {
        let current = model.limits(agent)
        let limits = rowsForDisplay(current, includeMissing: true)
        let direct = model.source(agent) == .direct
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                let size: CGFloat = agent == .claude ? 29 : 36
                Image(nsImage: agent.artwork(dark: scheme == .dark)).renderingMode(.original).resizable().scaledToFit()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: agent == .claude ? 7 : 0))
                    .frame(width: 36, height: 36)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(agent.rawValue).font(.system(size: 14, weight: .semibold))
                    if let reading = model.readings[agent] {
                        let source = model.pools[agent] == nil ? (agent == .claude ? "상태 표시줄" : "CLI") : "OpenCodex"
                        Text(source + " · " + timestamp(reading.date))
                            .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                            .help(reading.date.formatted() + " 조회")
                    }
                }
                Spacer()
                if let value = model.primary(agent) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if let wait = value.waitTime(at: model.now), let reset = value.reset {
                            Label(wait, systemImage: "clock.arrow.circlepath")
                                .font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                                .foregroundStyle(.red)
                                .accessibilityLabel(Limit.timeUntil(reset, from: model.now) + " 후 초기화")
                        } else {
                            Text(value.display(model.displayMode)).font(.system(size: 23, weight: .bold, design: .rounded)).monospacedDigit()
                                .foregroundStyle((value.remaining ?? 100) <= 10 ? Color.red : .primary)
                            if value.period == .week { weeklyIcon }
                            Text((value.period == .fiveHours ? "5시간 " : "") + value.suffix(model.displayMode))
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }.help(value.label + " 기준")
                } else if model.loading.contains(agent) {
                    Text("조회 중…").foregroundStyle(.secondary).font(.caption)
                } else if (model.pools[agent]?.count ?? 0) > 1 && model.account(agent) == nil {
                    Text("—").foregroundStyle(.secondary)
                } else if direct && agent == .claude && !model.linked {
                    Button("연결 설정…") { openSettings() }.controlSize(.small)
                } else if direct && agent == .gemini && !model.enabled {
                    Button("조회 시작") { model.enabled = true; model.query(.gemini) }.controlSize(.small)
                } else if !direct && model.needsLocation {
                    Text("조회 대기").font(.caption).foregroundStyle(.secondary)
                } else if !direct || agent != .claude {
                    Button("다시 시도") { model.query(agent) }.controlSize(.small)
                }
            }
            if let accounts = model.pools[agent], accounts.count > 1 {
                accountPicker(agent, accounts)
            }
            if !limits.isEmpty {
                rows(session.expanded ? limits : Array(limits.prefix(4)), agent)
            }
            if limits.count > 4 {
                Button(session.expanded ? "접기" : "한도 \(limits.count)개 모두 보기") { session.expanded.toggle() }
                    .buttonStyle(.link).font(.caption)
            }
            if let error = model.errors[agent] {
                if direct || !model.needsLocation || !limits.isEmpty {
                    Text((limits.isEmpty ? "" : "* 이전 값 · ") + error).foregroundStyle(.secondary).font(.caption)
                }
            } else if limits.isEmpty && !model.loading.contains(agent) {
                Text(hint(agent)).foregroundStyle(.secondary).font(.system(size: 11))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.primary.opacity(0.055)))
    }

    private func accountLimits(_ account: QuotaAccount, _ agent: Agent) -> [Limit] {
        Reading(account.limits, date: model.readings[agent]?.date ?? model.now).active(at: model.now)
    }

    private func accountTitle(_ account: QuotaAccount, _ agent: Agent) -> String {
        var tags = [String]()
        if let time = account.recentUse { tags.append("최근 사용 " + timestamp(time)) }
        if account.active { tags.append("OpenCodex 선택") }
        if model.decreased[agent]?.contains(account.id) == true { tags.append("잔여량 감소") }
        if account.paused { tags.append("일시 정지") }
        return tags.isEmpty ? account.name : account.name + "  (" + tags.joined(separator: " · ") + ")"
    }

    private func displayTitle(_ account: QuotaAccount?, _ agent: Agent) -> String {
        guard let account else { return "표시할 계정 선택" }
        if model.pinned[agent] != nil { return "표시 고정 · " + account.name }
        if account.recentUse != nil { return "최근 사용 · " + account.name }
        return "OpenCodex 선택 · " + account.name
    }

    func accountMenu(_ agent: Agent, _ accounts: [QuotaAccount]) -> NSMenu {
        let menu = NSMenu()
        let follow = agent == .codex ? "자동 표시 · 최근 사용 우선" : "OpenCodex 선택 따라가기"
        menu.addItem(AccountItem(follow, selected: model.pinned[agent] == nil) { [model] in
            model.pick(nil, for: agent)
        })
        menu.addItem(.separator())
        for account in accounts {
            let summary = rowsForDisplay(accountLimits(account, agent), includeMissing: false).map { limit in
                let label = limit.label.replacingOccurrences(of: "주간", with: "🗓")
                let amount = limit.waitTime(at: model.now).map { "↻ " + $0 } ?? limit.detail(model.displayMode)
                return label + " " + amount
            }.joined(separator: "  ")
            let status = account.needsReauth ? "재인증 필요" : summary
            let name = accountTitle(account, agent) + "   " + status
            menu.addItem(AccountItem(name, selected: model.pinned[agent] == account.id) { [model, id = account.id] in
                model.pick(id, for: agent)
            })
        }
        return menu
    }

    @ViewBuilder
    private func accountPicker(_ agent: Agent, _ accounts: [QuotaAccount]) -> some View {
        let selected = model.account(agent)
        AccountButton(title: displayTitle(selected, agent), pinned: model.pinned[agent] != nil) {
            accountMenu(agent, accounts)
        }
        if let selected, let other = accounts.first(where: {
            $0.id != selected.id && ($0.active || $0.recentUse != nil || accounts.count == 2)
        }) {
            let value = Limit.primary(in: accountLimits(other, agent), preferring: model.preferredPeriod)
            HStack(spacing: 5) {
                if model.decreased[agent]?.contains(other.id) == true {
                    Image(systemName: "arrow.down.right").help("직전 조회보다 잔여량이 줄었습니다.")
                }
                Text(displayTitleForOther(other)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                if let value {
                    if value.period == .week { weeklyIcon }
                    else { Text(value.label).lineLimit(1) }
                    if let wait = value.waitTime(at: model.now), let reset = value.reset {
                        Label(wait, systemImage: "clock.arrow.circlepath")
                            .fontDesign(.rounded).monospacedDigit()
                            .accessibilityLabel(Limit.timeUntil(reset, from: model.now) + " 후 초기화")
                    } else { Text(value.detail(model.displayMode)).monospacedDigit() }
                } else { Text(other.needsReauth ? "재인증 필요" : "—") }
            }
            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 5)
            .help(accountTitle(other, agent))
        }
    }

    private func displayTitleForOther(_ account: QuotaAccount) -> String {
        if account.recentUse != nil { return "최근 사용 · " + account.name }
        return account.active ? "OpenCodex 선택 · " + account.name : account.name
    }

    private func rowsForDisplay(_ limits: [Limit], includeMissing: Bool) -> [Limit] {
        guard limits.contains(where: { $0.period != nil }) else { return limits }
        var result = [Limit]()
        var groups = Set<String>()
        for limit in limits {
            guard limit.period != nil else { result.append(limit); continue }
            let prefix = limit.label.components(separatedBy: " · ").dropLast().joined(separator: " · ")
            guard groups.insert(prefix).inserted else { continue }
            for period in model.preferredPeriod.displayOrder {
                let matches = limits.filter {
                    $0.period == period && $0.label.components(separatedBy: " · ").dropLast().joined(separator: " · ") == prefix
                }
                if matches.isEmpty && includeMissing {
                    let label = prefix.isEmpty ? period.rawValue : prefix + " · " + period.rawValue
                    result.append(Limit(label, remaining: nil, reset: nil))
                } else { result += matches }
            }
        }
        return result
    }

    private func timestamp(_ date: Date) -> String {
        let today = Calendar.current.isDate(date, inSameDayAs: model.now)
        let fields = Calendar.current.dateComponents([.month, .day, .hour, .minute], from: date)
        let time = String(format: "%02d:%02d", fields.hour ?? 0, fields.minute ?? 0)
        return today ? time : "\(fields.month ?? 0)/\(fields.day ?? 0) " + time
    }

    private func hint(_ agent: Agent) -> String {
        if let account = model.account(agent) {
            return account.needsReauth ? "OpenCodex에서 이 계정을 다시 인증하세요." : "OpenCodex에서 현재 한도를 제공하지 않습니다."
        }
        if (model.pools[agent]?.count ?? 0) > 1 {
            return "사용 중인 계정을 확인할 수 없습니다. 표시할 계정을 선택하세요."
        }
        return switch agent {
        case .claude: model.linked ? "Claude Code에서 다음 응답을 받으면 표시됩니다." : "상태 표시줄을 연결하면 사용량이 표시됩니다."
        case .gemini where !model.enabled: "터미널에서 agy에 로그인한 뒤 조회하세요."
        default: "한도 초기화 후 새 정보를 기다리고 있습니다."
        }
    }

    private func rows(_ limits: [Limit], _ agent: Agent) -> some View {
        VStack(spacing: 10) {
            ForEach(limits.indices, id: \.self) { index in
                let limit = limits[index]
                VStack(spacing: 5) {
                    HStack(spacing: 6) {
                        if limit.period == .week {
                            if limit.label != "주간" {
                                Text(String(limit.label.dropLast(" · 주간".count))).lineLimit(1)
                            }
                            weeklyIcon
                        } else {
                            Text(limit.label).fontWeight(.medium).lineLimit(1).help(limit.label)
                        }
                        if limits.count > 1 {
                            Text(limit.detail(model.displayMode)).monospacedDigit().fontWeight(.semibold)
                                .foregroundStyle((limit.remaining ?? 100) <= 10 ? Color.red : .primary)
                        }
                        Spacer(minLength: 1)
                        if limit.remaining == nil && limit.count == nil {
                            Text("현재 값 없음").foregroundStyle(.secondary)
                        } else if let reset = limit.reset, let duration = limit.compactReset(at: model.now) {
                            if limit.isExhausted {
                                Image(systemName: "clock.arrow.circlepath").foregroundStyle(.red)
                            }
                            Text(duration + " 후 초기화").fontDesign(.rounded).monospacedDigit()
                                .foregroundStyle(.secondary).fixedSize()
                                .accessibilityLabel(Limit.timeUntil(reset, from: model.now) + " 후 초기화")
                                .help(reset.formatted(date: .long, time: .shortened))
                        }
                    }.font(.system(size: 11))
                    if let value = limit.percentage(model.displayMode) {
                        Capsule().fill(.primary.opacity(0.08)).frame(height: 6)
                            .overlay(alignment: .leading) {
                                GeometryReader { geo in
                                    Capsule().fill(agent.fill)
                                        .frame(width: geo.size.width * value / 100)
                                    if let fraction = limit.paceFraction(model.displayMode, at: model.now) {
                                        paceMarker(fraction, in: geo.size)
                                    }
                                }
                            }
                    }
                }.accessibilityElement(children: .combine)
            }
        }
    }

    private func paceMarker(_ fraction: Double, in size: CGSize) -> some View {
        let remaining = model.displayMode == .remaining
        let time = remaining ? "남은 시간" : "경과 시간"
        let label = "사용 속도 기준선 · " + time + " " + fraction.formatted(.percent.precision(.fractionLength(0)))
        let hint = remaining ? "막대가 선에 못 미치면 사용 속도가 빠릅니다." : "막대가 선을 넘으면 사용 속도가 빠릅니다."
        let x = min(max(1, (size.width * fraction).rounded()), size.width - 1)
        return Capsule().fill(.primary.opacity(0.85))
            .frame(width: 2, height: 10)
            .background { Capsule().fill(cardBackground).padding(-1) }
            .position(x: x, y: size.height / 2)
            .contentShape(Rectangle())
            .help(label + "\n" + hint)
            .accessibilityElement()
            .accessibilityLabel(label)
    }

    private var weeklyIcon: some View {
        Image(systemName: "calendar").accessibilityLabel("주간 한도").help("주간 한도")
    }
}

import CryptoKit
import Foundation

extension Agent {
    var provider: String {
        switch self {
        case .codex: "openai"
        case .claude: "anthropic"
        case .gemini: "google-antigravity"
        }
    }
}

public struct QuotaAccount: Sendable, Identifiable {
    public let id: String
    public fileprivate(set) var name: String
    public fileprivate(set) var active: Bool
    public fileprivate(set) var recentUse: Date?
    fileprivate let usageLabel: String?
    public let needsReauth: Bool
    public let paused: Bool
    public let limits: [Limit]

    public func decreased(since previous: QuotaAccount) -> Bool {
        guard id == previous.id else { return false }
        return limits.contains { limit in
            guard let remaining = limit.remaining else { return false }
            return previous.limits.contains {
                $0.label == limit.label && $0.reset == limit.reset && ($0.remaining ?? -1) > remaining
            }
        }
    }
}

extension Quota {
    public static func accounts(_ data: Data, agent: Agent,
                                current: () -> Data? = { nil }, timeline: () -> Data? = { nil }) -> [QuotaAccount] {
        guard let root = object(data) else { return [] }
        return accounts(root, agent: agent, current: { current().flatMap(object) },
                        timeline: { timeline().flatMap(object) })
    }

    static func accounts(_ root: Object, agent: Agent,
                         current: () -> Object?, timeline: () -> Object?) -> [QuotaAccount] {
        guard let rows = root["accounts"] as? [Object] else { return [] }
        var seen = Set<String>()
        var accounts = rows.compactMap { row -> QuotaAccount? in
            guard row["provider"] as? String == agent.provider,
                  row["type"] as? String == (agent == .codex ? "codex" : "oauth"),
                  let id = row["id"] as? String, !id.isEmpty, seen.insert(id).inserted else { return nil }
            let unavailable = row["quotaUnavailable"] as? Bool == true
            let quota = unavailable ? [:] : (row["quota"] as? Object ?? [:])
            let alias = row["label"] as? String ?? ""
            let plan = row["plan"] as? String
            let email = row["email"] as? String ?? (alias.contains("@") ? alias : nil)
            let name: String
            if !alias.isEmpty, alias != plan, !alias.contains("@"),
               alias.range(of: #"^Account [0-9]+$"#, options: .regularExpression) == nil {
                name = alias
            } else if let email, let user = email.split(separator: "@").first {
                let masked = user.contains("*") ? String(user) : String(user.prefix(3)) + "•••"
                name = masked + (plan.map { " · \($0)" } ?? "")
            } else {
                name = plan ?? "계정"
            }
            var limits = [Limit]()
            let short = number(quota["shortWindowSeconds"])
            if let five = used(quota["fiveHourPercent"], label: "5시간", reset: quota["fiveHourResetAt"]) {
                limits.append(five)
            } else if short == nil || short == 18_000,
                      let five = used(quota["shortPercent"], label: "5시간", reset: quota["shortResetAt"]) {
                limits.append(five)
            }
            if let week = used(quota["weeklyPercent"], label: "주간", reset: quota["weeklyResetAt"]) {
                limits.append(week)
            }
            if agent == .gemini, let windows = quota["customWindows"] as? [Object] {
                for window in windows {
                    guard let label = window["label"] as? String else { continue }
                    let weekly = label.hasSuffix(" (Weekly)")
                    let base = weekly ? String(label.dropLast(" (Weekly)".count)) : label
                    let family = ["Gem": "Gemini", "Cla": "Claude", "Argon": "Argon"][base]
                    let paired = windows.contains { $0["label"] as? String == base + " (Weekly)" }
                    let title = (family ?? base) + (weekly ? " · 주간" : (paired ? " · 5시간" : ""))
                    if let limit = used(window["percent"], label: title, reset: window["resetAt"]) {
                        limits.append(limit)
                    }
                }
            }
            let reauth = row["needsReauth"] as? Bool == true
            let main = agent == .codex && (id == "__main__" || row["slotKind"] as? String == "native-main")
            return QuotaAccount(id: id, name: main ? "Codex 앱 · " + name : name, active: row["active"] as? Bool == true,
                                usageLabel: main ? "main" : row["logLabel"] as? String,
                                needsReauth: reauth, paused: row["paused"] as? Bool == true,
                                limits: reauth ? [] : limits)
        }
        // The list can predate an account switch. A null current ID explicitly clears the selection.
        let marked = accounts.filter(\.active)
        var activeID = marked.count == 1 ? marked.first?.id : nil
        let notes = root["notes"] as? [String] ?? []
        let direct = agent == .codex && notes.contains { $0.hasPrefix("openai is in direct mode") }
        if direct {
            // In direct mode OpenCodex reports the saved pool choice even though it is not in use.
            activeID = "__main__"
        } else if accounts.count > 1, let result = current(),
                  result["provider"] as? String == agent.provider,
                  result["type"] as? String == (agent == .codex ? "codex" : "oauth"),
                  let id = result["activeId"] {
            activeID = id as? String
        }
        if agent == .codex, !direct, accounts.count > 1, let result = timeline(),
           let usage = recentCodexUsage(result, now: Date()) {
            let matching = accounts.indices.filter { accounts[$0].usageLabel == usage.label }
            if matching.count == 1 { accounts[matching[0]].recentUse = usage.minute }
        }
        var names = [String: Int]()
        for account in accounts { names[account.name, default: 0] += 1 }
        for i in accounts.indices {
            accounts[i].active = accounts[i].id == activeID
            // Only disambiguate identical masked names. The tag stays the same after a reorder.
            if names[accounts[i].name, default: 0] > 1 {
                let tag = SHA256.hash(data: Data(accounts[i].id.utf8)).prefix(2)
                accounts[i].name += " · " + tag.map { String(format: "%02X", $0) }.joined()
            }
        }
        return accounts
    }

    // Only use a uniquely identified account in the latest non-empty minute. No request logs.
    static func recentCodexUsage(_ result: Object, now: Date) -> (label: String, minute: Date)? {
        guard result["grouping"] as? String == "modelAccount", result["metric"] as? String == "total",
              result["aggregation"] as? String == "sum", number(result["bucketSeconds"]) == 60,
              number(result["missingMeasurements"]) == 0, result["truncated"] as? Bool == false,
              let end = date(result["end"]), (-60...60).contains(end.timeIntervalSince(now)),
              let rows = result["series"] as? [Object] else { return nil }
        var latest: Date?
        var labels = Set<String>()
        for row in rows where row["provider"] as? String == Agent.codex.provider {
            guard let points = row["points"] as? [NSNumber], Double(points.count) == number(result["buckets"]) else { return nil }
            guard let index = points.lastIndex(where: { $0.doubleValue > 0 }) else { continue }
            let minute = end.addingTimeInterval(-60 * Double(points.count - index))
            if minute > (latest ?? .distantPast) {
                latest = minute
                labels.removeAll()
            }
            if minute == latest { labels.insert(row["accountLogLabel"] as? String ?? "unknown") }
        }
        guard let latest, (0...300).contains(now.timeIntervalSince(latest)),
              labels.count == 1, let label = labels.first, label != "unknown", !label.isEmpty else { return nil }
        return (label, latest)
    }
}

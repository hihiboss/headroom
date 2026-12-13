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
    public let name: String
    public let active: Bool
    public let needsReauth: Bool
    public let paused: Bool
    public let limits: [Limit]
}

extension Quota {
    public static func accounts(_ data: Data, agent: Agent) -> [QuotaAccount] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? Object,
              let rows = root["accounts"] as? [Object] else { return [] }
        return rows.enumerated().compactMap { index, row in
            guard row["provider"] as? String == agent.provider,
                  row["type"] as? String == (agent == .codex ? "codex" : "oauth"),
                  let id = row["id"] as? String, !id.isEmpty else { return nil }
            let unavailable = row["quotaUnavailable"] as? Bool == true
            let quota = unavailable ? [:] : (row["quota"] as? Object ?? [:])
            let alias = row["label"] as? String ?? ""
            let plan = row["plan"] as? String
            let email = row["email"] as? String
            let name: String
            if !alias.isEmpty && alias != plan && !alias.contains("@") {
                name = alias
            } else if let email, let user = email.split(separator: "@").first {
                name = "\(user.prefix(3))•••" + (plan.map { " · \($0)" } ?? "")
            } else {
                name = plan ?? "계정 \(index + 1)"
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
            return QuotaAccount(id: id, name: name, active: row["active"] as? Bool == true,
                                needsReauth: reauth, paused: row["paused"] as? Bool == true,
                                limits: reauth ? [] : limits)
        }
    }
}

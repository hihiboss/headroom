import Foundation

public enum Agent: String, CaseIterable, Codable, Sendable {
    case codex = "Codex"
    case claude = "Claude Code"
    case gemini = "Antigravity"
}

public struct Limit: Codable, Sendable, Equatable {
    public let label: String
    public let remaining: Double?
    public let count: Int?
    public let reset: Date?
    private let windowMinutes: Int?

    public init(_ label: String, remaining: Double?, count: Int? = nil, reset: Date?, windowMinutes: Int? = nil) {
        self.label = label
        self.remaining = remaining
        self.count = count
        self.reset = reset
        self.windowMinutes = windowMinutes
    }

    public enum Period: String, Sendable {
        case fiveHours = "5시간"
        case week = "주간"

        public var displayOrder: [Period] {
            self == .fiveHours ? [.fiveHours, .week] : [.week, .fiveHours]
        }

        static func parse(_ raw: String) -> Period? {
            let key = raw.lowercased().filter { $0.isLetter || $0.isNumber }
            switch key {
            case "5시간", "5h", "5hr", "5hrs", "5hour", "5hours", "fivehour", "fivehours", "300m": return .fiveHours
            case "주간", "7일", "7d", "7day", "7days", "sevenday", "sevendays", "week", "weekly", "1week", "1w": return .week
            default: return nil
            }
        }
    }

    public var period: Period? {
        if let period = Period(rawValue: label) { return period }
        return Period.parse(label.components(separatedBy: " · ").last ?? label)
    }

    public static func primary(in limits: [Limit], preferring preferredPeriod: Period = .fiveHours) -> Limit? {
        // Compare remaining values only within the same time window.
        for period in preferredPeriod.displayOrder {
            let group = limits.lazy.filter { $0.period == period }
            if let best = group.min(by: { ($0.remaining ?? .infinity) < ($1.remaining ?? .infinity) }) {
                return best
            }
        }
        return limits.first
    }

    public var isExhausted: Bool { remaining == 0 || count == 0 }

    public func waitTime(at now: Date) -> String? {
        isExhausted ? compactReset(at: now) : nil
    }

    public func compactReset(at now: Date) -> String? {
        guard let reset, reset > now else { return nil }
        let seconds = reset.timeIntervalSince(now)
        let hours = Int(seconds / 3600)
        if hours >= 24 { return "\(hours / 24)d \(hours % 24)h" }
        let minutes = Int(ceil(seconds / 60))
        if hours == 0 { return "\(minutes)m" }
        return "\(minutes / 60)h \(minutes % 60)m"
    }

    public static func timeUntil(_ reset: Date, from now: Date) -> String {
        let minutes = max(1, Int(ceil(reset.timeIntervalSince(now) / 60)))
        if minutes >= 1440 {
            let hours = minutes / 60 % 24
            return "\(minutes / 1440)일" + (hours == 0 ? "" : " \(hours)시간")
        }
        if minutes >= 60 {
            let rest = minutes % 60
            return "\(minutes / 60)시간" + (rest == 0 ? "" : " \(rest)분")
        }
        return "\(minutes)분"
    }

    public enum DisplayMode: String, Sendable {
        case remaining, used
    }

    public func percentage(_ mode: DisplayMode) -> Double? {
        remaining.map { mode == .used ? 100 - $0 : $0 }
    }

    // At an even pace, the share of quota left matches the share of time left.
    public func paceFraction(_ mode: DisplayMode, at now: Date) -> Double? {
        guard remaining != nil, let reset else { return nil }
        let duration: TimeInterval
        if let windowMinutes {
            duration = Double(windowMinutes) * 60
        } else {
            switch period {
            case .fiveHours: duration = 5 * 3600
            case .week: duration = 7 * 86_400
            case nil: return nil
            }
        }
        let secondsLeft = reset.timeIntervalSince(now)
        guard secondsLeft > 0, secondsLeft <= duration else { return nil }
        let fraction = secondsLeft / duration
        return mode == .remaining ? fraction : 1 - fraction
    }

    public var display: String { display(.remaining) }

    public func display(_ mode: DisplayMode) -> String {
        if let value = percentage(mode) {
            if value > 0 && value < 1 { return "<1%" }
            return "\(Int(value.nextUp.rounded(.down)))%"
        }
        return count.map { "\($0)회" } ?? "—"
    }
}

public struct Reading: Codable, Sendable {
    public let limits: [Limit]
    public let date: Date

    public init(_ limits: [Limit], date: Date = Date()) {
        self.limits = limits
        self.date = date
    }

    public func active(at now: Date) -> [Limit] {
        limits.filter { ($0.reset ?? date.addingTimeInterval(3600)) > now }
    }
}

public enum Quota {
    typealias Object = [String: Any]

    static func object(_ data: Data) -> Object? {
        try? JSONSerialization.jsonObject(with: data) as? Object
    }

    static func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
              n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }

    static func date(_ value: Any?) -> Date? {
        if let time = number(value) { return Date(timeIntervalSince1970: time > 1e11 ? time / 1000 : time) }
        guard let s = value as? String else { return nil }
        let f = ISO8601DateFormatter()
        if let date = f.date(from: s) { return date }
        f.formatOptions.insert(.withFractionalSeconds)
        return f.date(from: s)
    }

    static func used(_ value: Any?, label: String, reset: Any?, windowMinutes: Int? = nil) -> Limit? {
        guard let n = number(value), (0...100).contains(n) else { return nil }
        return Limit(label, remaining: 100 - n, reset: date(reset), windowMinutes: windowMinutes)
    }

    public static func claude(_ data: Data) -> [Limit] {
        guard let root = object(data),
              let rates = root["rate_limits"] as? Object else { return [] }
        return [("five_hour", "5시간"), ("seven_day", "주간"), ("spend_limit", "지출 한도")].compactMap { key, title in
            guard let window = rates[key] as? Object else { return nil }
            return used(window["used_percentage"], label: title, reset: window["resets_at"])
        }
    }

    static func codex(_ result: Object) -> [Limit] {
        guard let rates = result["rateLimits"] as? Object else { return [] }
        return ["primary", "secondary"].compactMap { key in
            guard let w = rates[key] as? Object else { return nil }
            let label: String
            let minutes = w["windowDurationMins"] as? Int
            switch minutes {
            case 10080: label = "주간"
            case 1440: label = "일간"
            case let m? where m > 0: label = m % 60 == 0 ? "\(m / 60)시간" : "\(m)분"
            default: label = key == "primary" ? "기본" : "추가"
            }
            return used(w["usedPercent"], label: label, reset: w["resetsAt"], windowMinutes: minutes)
        }
    }

    public static func antigravity(_ data: Data) -> [Limit] {
        guard let root = object(data) else { return [] }
        return antigravity(root)
    }

    static func antigravity(_ result: Object) -> [Limit] {
        var root = result
        if let response = root["response"] as? String, let nested = object(Data(response.utf8)) {
            root = nested
        }
        let quota = root["quota"] as? Object ?? root
        guard let groups = quota["groups"] as? [Object] else { return [] }
        return groups.flatMap { group -> [Limit] in
            guard let buckets = group["buckets"] as? [Object] else { return [] }
            let name = group["name"] as? String
            return buckets.compactMap { b in
                guard b["disabled"] as? Bool != true else { return nil }
                let rawWindow = (b["window"] ?? b["name"]) as? String
                let window = rawWindow.flatMap { Limit.Period.parse($0)?.rawValue ?? $0 }
                let parts = [name, window == name ? nil : window].compactMap { $0 }.filter { !$0.isEmpty }
                let label = parts.isEmpty ? "모델 한도" : parts.joined(separator: " · ")
                let reset = date(b["reset_time"])
                if let f = number(b["remaining_fraction"]), (0...1).contains(f) {
                    return Limit(label, remaining: f * 100, reset: reset)
                }
                if let n = number(b["remaining_amount"]), n >= 0, let count = Int(exactly: n) {
                    return Limit(label, remaining: nil, count: count, reset: reset)
                }
                return nil
            }
        }
    }
}

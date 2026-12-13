import Foundation
import Darwin

public enum QueryError: Error {
    case missing, unavailable, login, timeout, empty
}

public enum Client {
    static var directories: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin",
                "\(home)/.npm-global/bin", "\(home)/.bun/bin", "\(home)/Library/pnpm",
                "\(home)/.volta/bin", "/Applications/Codex.app/Contents/Resources"] +
            (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
    }

    private static func executable(_ name: String) throws -> URL {
        for dir in directories where dir.hasPrefix("/") {
            let url = URL(fileURLWithPath: dir).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        throw QueryError.missing
    }

    // Run off the main thread. Poll both output streams so an interactive login cannot block the menu.
    public static func query(_ agent: Agent) throws -> Reading {
        if agent == .claude {
            guard let reading = ClaudeLink().read() else { throw QueryError.empty }
            return reading
        }
        let data = try run(agent)
        let limits: [Limit]
        if agent == .codex {
            let result = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            limits = Quota.codex(result ?? [:])
        } else {
            limits = Quota.antigravity(data)
        }
        guard !limits.isEmpty else { throw QueryError.empty }
        return Reading(limits)
    }

    public static func accounts(_ agent: Agent, command: URL? = OpenCodexLocation.detect()) throws -> [QuotaAccount] {
        guard let command else { throw QueryError.missing }
        let data = try run(agent, openCodex: command)
        let accounts = Quota.accounts(data, agent: agent, current: {
            try? run(agent, openCodex: command, query: .current)
        }, timeline: {
            try? run(agent, openCodex: command, query: .timeline)
        })
        guard !accounts.isEmpty else { throw QueryError.empty }
        return accounts
    }

    private enum AccountQuery { case list, current, timeline }

    private static func run(_ agent: Agent, openCodex: URL? = nil, query: AccountQuery = .list) throws -> Data {
        let task = Process()
        let rpc = agent == .codex && openCodex == nil
        if let openCodex {
            task.executableURL = openCodex
            task.arguments = switch query {
            case .list: ["account", "list", agent.provider, "--quota", "--json"]
            case .current: ["account", "current", agent.provider, "--json"]
            case .timeline: ["companion", "timeline", "--hours", "6", "--bucket-minutes", "1",
                             "--grouping", "modelAccount", "--metric", "total", "--aggregation", "sum", "--json"]
            }
        } else {
            task.executableURL = try executable(rpc ? "codex" : "agy")
            task.arguments = rpc ? ["app-server"] : ["usage", "--json"]
        }
        task.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        var env = ProcessInfo.processInfo.environment
        var path = directories.filter { $0.hasPrefix("/") }
        if let openCodex { path.insert(openCodex.deletingLastPathComponent().path, at: 0) }
        env["PATH"] = path.joined(separator: ":")
        task.environment = env
        let input = Pipe(), output = Pipe(), errors = Pipe()
        task.standardInput = input
        task.standardOutput = output
        task.standardError = errors
        try task.run()
        defer {
            try? input.fileHandleForWriting.close()
            if task.isRunning { task.terminate() }
        }
        func send(_ message: String) throws {
            try input.fileHandleForWriting.write(contentsOf: Data((message + "\n").utf8))
        }
        if rpc {
            try send(#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"headroom","version":"1.3"}}}"#)
        }
        let end = ProcessInfo.processInfo.systemUptime + (query == .list ? 18 : 4)
        var buffer = Data()
        var fds = [output, errors].map { pollfd(fd: $0.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0) }
        var bytes = [UInt8](repeating: 0, count: 16384)
        while ProcessInfo.processInfo.systemUptime < end {
            guard poll(&fds, 2, 300) > 0 else { continue }
            for i in [1, 0] where fds[i].revents != 0 {
                let size = Darwin.read(fds[i].fd, &bytes, bytes.count)
                if size <= 0 {
                    fds[i].fd = -1
                    if i == 0 { throw QueryError.unavailable }
                    continue
                }
                let chunk = Data(bytes.prefix(size))
                if openCodex == nil && agent == .gemini {
                    let s = String(decoding: chunk, as: UTF8.self).lowercased()
                    if ["authentication required", "accounts.google.com", "not logged in", "authentication failed"].contains(where: s.contains) {
                        throw QueryError.login
                    }
                }
                guard i == 0 else { continue }
                buffer.append(chunk)
                guard buffer.count < 2_000_000 else { throw QueryError.unavailable }
                if !rpc {
                    if (try? JSONSerialization.jsonObject(with: buffer)) != nil { return buffer }
                    continue
                }
                while let split = buffer.firstIndex(of: 10) {
                    let line = buffer[..<split]
                    buffer.removeSubrange(...split)
                    guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                          let id = obj["id"] as? Int else { continue }
                    guard let result = obj["result"] as? [String: Any] else {
                        let error = String(describing: obj["error"]).lowercased()
                        if error.contains("login") || error.contains("auth") { throw QueryError.login }
                        throw QueryError.unavailable
                    }
                    if id == 1 {
                        try send(#"{"method":"initialized","params":{}}"#)
                        try send(#"{"id":2,"method":"account/rateLimits/read","params":{}}"#)
                    } else if id == 2 {
                        return try JSONSerialization.data(withJSONObject: result)
                    }
                }
            }
        }
        throw QueryError.timeout
    }
}

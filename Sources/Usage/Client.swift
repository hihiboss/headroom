import Foundation
import Darwin

public enum QueryError: Error {
    case missing, unavailable, login, timeout, empty
}

// Some CLIs leave stdout open after the response. Frame UTF-8 JSON incrementally
// so we can parse it once, without waiting for EOF or re-reading earlier chunks.
struct JSONFrame {
    private var depth = 0
    private var quoted = false
    private var escaped = false

    mutating func append(_ bytes: some Collection<UInt8>) -> Bool {
        for byte in bytes {
            if escaped { escaped = false; continue }
            if byte == UInt8(ascii: "\"") { quoted.toggle(); continue }
            if quoted { escaped = byte == UInt8(ascii: "\\"); continue }
            switch byte {
            case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
            case UInt8(ascii: "}"), UInt8(ascii: "]"): depth -= 1
            default: continue
            }
            if depth == 0 { return true }
        }
        return false
    }
}

enum CLITrust {
    // Check the location of a shim as well as the file it ultimately launches.
    static func executable(_ url: URL) -> Bool {
        guard url.isFileURL, FileManager.default.isExecutableFile(atPath: url.path) else { return false }
        let target = url.resolvingSymlinksInPath()
        var info = stat()
        guard lstat(target.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == 0 || info.st_uid == geteuid(), info.st_mode & 0o6022 == 0 else { return false }
        return directory(url.deletingLastPathComponent().path) && parents(target.deletingLastPathComponent())
    }

    static func directory(_ path: String) -> Bool {
        guard path.hasPrefix("/"), !path.contains(":") else { return false }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        return parents(url) && parents(url.resolvingSymlinksInPath())
    }

    private static func parents(_ url: URL) -> Bool {
        var dir = url
        while dir.path != "/" {
            var info = stat()
            // macOS uses the admin group (80) for /Applications and Homebrew.
            guard stat(dir.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                  info.st_uid == 0 || info.st_uid == geteuid(),
                  info.st_mode & 0o002 == 0, info.st_mode & 0o020 == 0 || info.st_gid == 80 else { return false }
            dir.deleteLastPathComponent()
        }
        return true
    }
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
            if CLITrust.executable(url) { return url }
        }
        throw QueryError.missing
    }

    // Run off the main thread. Poll both output streams so an interactive login cannot block the menu.
    public static func query(_ agent: Agent) throws -> Reading {
        if agent == .claude {
            guard let reading = ClaudeLink().read() else { throw QueryError.empty }
            return reading
        }
        let result = try run(agent)
        let limits = agent == .codex ? Quota.codex(result) : Quota.antigravity(result)
        guard !limits.isEmpty else { throw QueryError.empty }
        return Reading(limits)
    }

    public static func accounts(_ agent: Agent, command: URL? = OpenCodexLocation.detect(),
                                refresh: Bool = false) throws -> [QuotaAccount] {
        guard let command else { throw QueryError.missing }
        let list = try run(agent, openCodex: command, refresh: refresh)
        let accounts = Quota.accounts(list, agent: agent, current: {
            try? run(agent, openCodex: command, query: .current)
        }, timeline: {
            try? run(agent, openCodex: command, query: .timeline)
        })
        guard !accounts.isEmpty else { throw QueryError.empty }
        return accounts
    }

    private enum AccountQuery { case list, current, timeline }

    private static func run(_ agent: Agent, openCodex: URL? = nil, query: AccountQuery = .list,
                            refresh: Bool = false) throws -> Quota.Object {
        let command: URL
        let arguments: [String]
        let rpc = agent == .codex && openCodex == nil
        if let openCodex {
            guard let trusted = OpenCodexLocation.command(at: openCodex) else { throw QueryError.missing }
            command = trusted
            arguments = switch query {
            case .list: ["account", "list", agent.provider, "--quota"] + (refresh ? ["--refresh"] : []) + ["--json"]
            case .current: ["account", "current", agent.provider, "--json"]
            case .timeline: ["companion", "timeline", "--hours", "6", "--bucket-minutes", "1",
                             "--grouping", "modelAccount", "--metric", "total", "--aggregation", "sum", "--json"]
            }
        } else {
            command = try executable(rpc ? "codex" : "agy")
            arguments = rpc ? ["app-server"] : ["usage", "--json"]
        }
        let allowed = ["USER", "LOGNAME", "LANG", "LC_ALL", "LC_CTYPE", "TMPDIR"]
        var env = ProcessInfo.processInfo.environment.filter { allowed.contains($0.key) }
        env["HOME"] = FileManager.default.homeDirectoryForCurrentUser.path
        var path = directories
        if openCodex != nil {
            path.insert(command.deletingLastPathComponent().path, at: 0)
        }
        env["PATH"] = path.filter(CLITrust.directory).joined(separator: ":")
        let child = try CLIProcess(command, arguments: arguments, environment: env, rpc: rpc)
        if rpc {
            try child.send(#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"headroom","version":"1.3"}}}"#)
        }
        let end = ProcessInfo.processInfo.systemUptime + (query == .list ? 18 : 4)
        return try withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 16_384) { bytes in
            try receive(from: child, until: end, rpc: rpc, checkLogin: openCodex == nil && agent == .gemini, using: bytes)
        }
    }

    private static func receive(from child: borrowing CLIProcess, until end: TimeInterval, rpc: Bool,
                                checkLogin: Bool, using bytes: UnsafeMutableBufferPointer<UInt8>) throws -> Quota.Object {
        var buffer = Data()
        var frame = JSONFrame()
        var fds = [child.output, child.errors].map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
        while ProcessInfo.processInfo.systemUptime < end {
            guard poll(&fds, 2, 300) > 0 else { continue }
            for i in [1, 0] where fds[i].revents != 0 {
                let size = Darwin.read(fds[i].fd, bytes.baseAddress, bytes.count)
                if size < 0 && errno == EINTR { continue }
                if size <= 0 {
                    fds[i].fd = -1
                    if i == 0 { throw QueryError.unavailable }
                    continue
                }
                let chunk = UnsafeBufferPointer(start: bytes.baseAddress, count: size)
                if checkLogin {
                    let s = String(decoding: chunk, as: UTF8.self).lowercased()
                    if ["authentication required", "accounts.google.com", "not logged in", "authentication failed"].contains(where: s.contains) {
                        throw QueryError.login
                    }
                }
                guard i == 0 else { continue }
                guard buffer.count + size < 2_000_000 else { throw QueryError.unavailable }
                let added = buffer.endIndex
                buffer.append(chunk)
                if !rpc {
                    guard frame.append(chunk) else { continue }
                    guard let json = try? JSONSerialization.jsonObject(with: buffer) else { throw QueryError.unavailable }
                    return json as? Quota.Object ?? [:]
                }
                // Search only new bytes and discard complete RPC lines in one operation.
                var start = buffer.startIndex
                for split in buffer[added...].indices where buffer[split] == 10 {
                    let line = buffer[start..<split]
                    start = split + 1
                    guard let obj = Quota.object(line),
                          let id = obj["id"] as? Int else { continue }
                    guard let result = obj["result"] as? [String: Any] else {
                        let error = String(describing: obj["error"]).lowercased()
                        if error.contains("login") || error.contains("auth") { throw QueryError.login }
                        throw QueryError.unavailable
                    }
                    if id == 1 {
                        try child.send(#"{"method":"initialized","params":{}}"#)
                        try child.send(#"{"id":2,"method":"account/rateLimits/read","params":{}}"#)
                    } else if id == 2 {
                        return result
                    }
                }
                if start != buffer.startIndex { buffer.removeSubrange(..<start) }
            }
        }
        throw QueryError.timeout
    }
}

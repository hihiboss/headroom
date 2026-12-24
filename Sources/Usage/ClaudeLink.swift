import Foundation

public struct ClaudeLink: Sendable {
    public let directory: URL
    let settings: URL
    var capture: URL { directory.appendingPathComponent("Capture") }
    var snapshot: URL { directory.appendingPathComponent("claude.json") }
    private let prefix = "\"$HOME/Library/Application Support/Headroom/Capture\""
    private let suffix = "\n)"

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        directory = home.appendingPathComponent("Library/Application Support/Headroom")
        settings = home.appendingPathComponent(".claude/settings.json")
    }

    // mkstemp creates a private file before any settings or usage data is written.
    private func writePrivate(_ data: Data, to destination: URL) throws {
        let template = destination.deletingLastPathComponent().appendingPathComponent(".headroom.XXXXXX")
        var path = Array(template.path.utf8CString)
        let descriptor = mkstemp(&path)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { unlink(path) }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try file.write(contentsOf: data)
        try file.close()
        guard rename(path, destination.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    public func save(_ data: Data) throws {
        try save(limits: Quota.claude(data))
    }

    public func save(limits: [Limit]) throws {
        guard !limits.isEmpty else { return }
        try writePrivate(JSONEncoder().encode(Reading(limits)), to: snapshot)
    }

    public func read() -> Reading? {
        guard let data = try? Data(contentsOf: snapshot) else { return nil }
        return try? JSONDecoder().decode(Reading.self, from: data)
    }

    public var connected: Bool {
        guard let data = try? Data(contentsOf: settings),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let line = root["statusLine"] as? [String: Any],
              let cmd = line["command"] as? String else { return false }
        return cmd.hasPrefix(prefix)
    }

    public enum LinkError: Error { case unsupported, changed }

    public func removeBackups(olderThan cutoff: Date? = nil) throws -> Int {
        // Keep deletion relative to the opened directory, even if its path changes.
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else {
            if errno == ENOENT { return 0 }
            throw LinkError.unsupported
        }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o022 == 0 else {
            throw LinkError.unsupported
        }
        var count = 0
        let prefix = "settings-before-"
        for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
            guard name.hasPrefix(prefix), name.hasSuffix(".json"),
                  UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(5))) != nil else { continue }
            guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw LinkError.changed }
            guard info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid() else { continue }
            if let cutoff, Double(info.st_mtimespec.tv_sec) >= cutoff.timeIntervalSince1970 { continue }
            guard unlinkat(fd, name, 0) == 0 else { throw CocoaError(.fileWriteUnknown) }
            count += 1
        }
        return count
    }

    public func configure(helper: URL, enable: Bool) throws {
        let fm = FileManager.default
        guard (try? fm.destinationOfSymbolicLink(atPath: settings.path)) == nil,
              (try? fm.destinationOfSymbolicLink(atPath: directory.path)) == nil else {
            throw LinkError.unsupported
        }
        let exists = fm.fileExists(atPath: settings.path)
        let original = exists ? try Data(contentsOf: settings) : Data("{}".utf8)
        guard var root = try JSONSerialization.jsonObject(with: original) as? [String: Any],
              root["statusLine"] == nil || root["statusLine"] is [String: Any] else {
            throw LinkError.unsupported
        }
        var line = root["statusLine"] as? [String: Any] ?? [:]
        let command = line["command"] as? String
        let pipeline = prefix + " --forward | (\n"
        if enable {
            guard root["statusLine"] == nil || (line["type"] as? String == "command" && command != nil),
                  command?.contains(prefix) != true else { throw LinkError.unsupported }
            try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            try fm.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            try Data(contentsOf: helper).write(to: capture, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: capture.path)
            line["type"] = "command"
            line["command"] = command.map { pipeline + $0 + suffix } ?? prefix
            root["statusLine"] = line
        } else if command == prefix {
            root.removeValue(forKey: "statusLine")
        } else if let command, command.hasPrefix(pipeline), command.hasSuffix(suffix) {
            line["command"] = String(command.dropFirst(pipeline.count).dropLast(suffix.count))
            root["statusLine"] = line
        } else {
            throw LinkError.changed
        }
        let updated = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        if exists {
            guard try Data(contentsOf: settings) == original else { throw LinkError.changed }
            try writePrivate(original, to: directory.appendingPathComponent("settings-before-\(UUID().uuidString).json"))
        } else if fm.fileExists(atPath: settings.path) {
            throw LinkError.changed
        }
        try writePrivate(updated, to: settings)
        if !enable {
            try? fm.removeItem(at: snapshot)
            try? fm.removeItem(at: capture)
        }
    }
}

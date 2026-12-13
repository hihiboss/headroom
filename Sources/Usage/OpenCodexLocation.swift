import Foundation

public enum OpenCodexLocation {
    public static let bundleID = "com.opencodex.desktop"

    // Accept the companion command, never the desktop app's GUI executable.
    public static func command(at location: URL) -> URL? {
        let candidate: URL
        if location.pathExtension.lowercased() == "app" {
            guard Bundle(url: location)?.bundleIdentifier == bundleID else { return nil }
            candidate = location.appendingPathComponent("Contents/MacOS/ocx")
        } else {
            guard ["ocx", "opencodex"].contains(location.lastPathComponent) else { return nil }
            candidate = location
        }
        guard FileManager.default.isExecutableFile(atPath: candidate.path),
              (try? candidate.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        else { return nil }
        return candidate
    }

    public static func detect(runningApp: URL? = nil, preferred: URL? = nil) -> URL? {
        if let preferred { return command(at: preferred) }
        if let runningApp, let tool = command(at: runningApp) { return tool }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let installations = [
            home.appendingPathComponent("Applications/OpenCodex.app"),
            URL(fileURLWithPath: "/Applications/OpenCodex.app"),
            home.appendingPathComponent(".opencodex-desktop/bin/ocx")
        ]
        for url in installations {
            if let tool = command(at: url) { return tool }
        }
        let managerPaths = [".nvm/current/bin", ".local/share/fnm/aliases/default/bin",
                            ".local/share/mise/shims", ".asdf/shims"]
        for path in Client.directories + managerPaths.map({ home.appendingPathComponent($0).path }) where path.hasPrefix("/") {
            if let tool = inDirectory(URL(fileURLWithPath: path)) { return tool }
        }
        // A Finder launch has no NVM shell initialization or version-specific PATH.
        let versions = home.appendingPathComponent(".nvm/versions/node")
        let nodes = (try? FileManager.default.contentsOfDirectory(at: versions, includingPropertiesForKeys: nil)) ?? []
        for node in nodes.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending })
            where node.lastPathComponent.hasPrefix("v") {
            if let tool = inDirectory(node.appendingPathComponent("bin")) { return tool }
        }
        return nil
    }

    private static func inDirectory(_ directory: URL) -> URL? {
        command(at: directory.appendingPathComponent("ocx"))
            ?? command(at: directory.appendingPathComponent("opencodex"))
    }
}

import Darwin
import Foundation

func check(_ ok: Bool, line: Int = #line) {
    guard ok else { fatalError("Failed at line \(line)") }
}

func codexWeeklyOnly() {
    let limits = Quota.codex(["rateLimits": ["primary": ["usedPercent": 1, "windowDurationMins": 10080, "resetsAt": 1800000000]]])
    check(limits.map(\.label) == ["주간"])
    check(limits.first?.display == "99%")
    check(Reading(limits).active(at: Date(timeIntervalSince1970: 1800000000)).isEmpty)
}

func claudePercentages() {
    let data = Data(#"{"rate_limits":{"five_hour":{"used_percentage":99.6},"seven_day":{"used_percentage":100},"spend_limit":{"used_percentage":-2}}}"#.utf8)
    check(Quota.claude(data).map(\.display) == ["<1%", "0%"])
    check(Quota.claude(Data(#"{"rate_limits":{"five_hour":{"used_percentage":true}}}"#.utf8)).isEmpty)
}

func splitCLIResponse() {
    let bytes = Array(#"  {"text":"닫기 } ] \" \\","list":[{},{"value":"["}]}"#.utf8)
    for split in 0..<bytes.count {
        var frame = JSONFrame()
        check(!frame.append(bytes[..<split]))
        check(frame.append(bytes[split...]))
    }
    var frame = JSONFrame()
    for index in bytes.indices {
        check(frame.append(bytes[index...index]) == (index == bytes.count - 1))
    }
}

func cliCleanup() throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: home) }
    try fm.createDirectory(at: home, withIntermediateDirectories: true)
    let cli = home.appendingPathComponent("ocx")
    func install(_ script: String) throws {
        try Data(script.utf8).write(to: cli)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
    }
    let descriptors = try fm.contentsOfDirectory(atPath: "/dev/fd").count
    let list = #"{"accounts":[{"id":"main","provider":"openai","type":"codex"}],"padding":"%0*d"}"#
    for script in ["#!/missing/headroom-test\n", "#!/bin/sh\nprintf '{'",
                   "#!/bin/sh\nprintf '\(list)' 2000000 0"] {
        try install(script)
        do {
            _ = try Client.accounts(.codex, command: cli)
            fatalError("Unlaunchable, incomplete and oversized responses must fail")
        } catch QueryError.unavailable {}
        check(try fm.contentsOfDirectory(atPath: "/dev/fd").count == descriptors)
    }

    // A complete response must work across reads, even if the writer ignores SIGTERM.
    try install("""
    #!/bin/sh
    trap '' TERM
    printf '%s' "$$" > "$0.pid"
    printf '%0200000d' 0 >&2
    printf '\(list)' 40000 0
    exec /bin/sleep 10
    """)
    let start = ProcessInfo.processInfo.systemUptime
    check(try Client.accounts(.codex, command: cli).first?.id == "main")
    check(ProcessInfo.processInfo.systemUptime - start < 10)
    let pid = try String(contentsOf: cli.appendingPathExtension("pid"), encoding: .utf8)
    check(waitpid(pid_t(pid)!, nil, WNOHANG) == -1 && errno == ECHILD)
    check(try fm.contentsOfDirectory(atPath: "/dev/fd").count == descriptors)

    try install("#!/bin/sh\nexec 0<&-\nprintf 'ready'")
    let child = try CLIProcess(cli, arguments: [], environment: ["HOME": home.path], rpc: true)
    var ready = pollfd(fd: child.output, events: Int16(POLLIN), revents: 0)
    check(poll(&ready, 1, 2000) == 1)
    do {
        try child.send("closed")
        fatalError("A closed RPC input must fail without terminating Headroom")
    } catch QueryError.unavailable {}
}

func modelGroups() {
    let data = Data(#"{"groups":[{"name":"Gemini","buckets":[{"window":"5h","remaining_fraction":0,"reset_time":"2027-01-15T08:00:00Z"},{"disabled":true,"remaining_fraction":1},{"window":"Week","remaining_fraction":0.6}]},{"name":"Claude","buckets":[{"remaining_amount":12}]}]}"#.utf8)
    let limits = Quota.antigravity(data)
    check(limits.map(\.display) == ["0%", "60%", "12회"])
    check(limits.first?.reset == Date(timeIntervalSince1970: 1800000000))
    check(limits.last?.label == "Claude")
}

func usageDisplay() {
    for (remaining, used) in [(100.0, "0%"), (99.6, "<1%"), (85.1, "14%"), (0.4, "99%"), (0, "100%")] {
        let limit = Limit("5시간", remaining: remaining, reset: nil)
        check(limit.display(.used) == used)
        check(limit.percentage(.remaining) == remaining)
        check(limit.percentage(.used) == 100 - remaining)
    }
    let count = Limit("모델 한도", remaining: nil, count: 12, reset: nil)
    check(count.display(.used) == "12회" && count.percentage(.used) == nil)
    check(Limit("주간", remaining: nil, reset: nil).display(.used) == "—")
}

func reversibleLink() throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: home) }
    let link = ClaudeLink(home: home)
    try fm.createDirectory(at: link.settings.deletingLastPathComponent(), withIntermediateDirectories: true)
    let data = Data(#"{"other":true,"statusLine":{"type":"command","padding":2,"command":"node $(which dashboard)"}}"#.utf8)
    try data.write(to: link.settings)
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: link.settings.path)
    try link.configure(helper: URL(fileURLWithPath: "/usr/bin/true"), enable: true)
    check(link.connected)
    try link.save(Data(#"{"private":"secret","rate_limits":{"five_hour":{"used_percentage":31}}}"#.utf8))
    check(link.read()?.limits.first?.display == "69%")
    check(!(try String(contentsOf: link.snapshot, encoding: .utf8)).contains("secret"))
    func permissions(_ file: URL) throws -> Int {
        try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as! Int
    }
    let backups = try fm.contentsOfDirectory(at: link.directory, includingPropertiesForKeys: nil)
        .filter { $0.lastPathComponent.hasPrefix("settings-before-") }
    check(backups.count == 1)
    check(try Data(contentsOf: backups[0]) == data)
    check(try permissions(link.directory) == 0o700)
    check(try permissions(link.settings) == 0o600)
    check(try permissions(backups[0]) == 0o600)
    check(try permissions(link.snapshot) == 0o600)
    try link.configure(helper: URL(fileURLWithPath: "/usr/bin/true"), enable: false)
    check(!link.connected)
    check(try permissions(link.settings) == 0o600)
    let restored = try JSONSerialization.jsonObject(with: Data(contentsOf: link.settings)) as? NSDictionary
    check(restored == (try JSONSerialization.jsonObject(with: data) as? NSDictionary))
}

func rejectLinkedStorage() throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: home) }
    let link = ClaudeLink(home: home)
    let target = home.appendingPathComponent("other")
    try fm.createDirectory(at: target, withIntermediateDirectories: true)
    try fm.createDirectory(at: link.directory.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.createSymbolicLink(at: link.directory, withDestinationURL: target)
    do {
        try link.configure(helper: URL(fileURLWithPath: "/usr/bin/true"), enable: true)
        fatalError("Linked storage must not receive helper files or settings")
    } catch ClaudeLink.LinkError.unsupported {}
    check(try fm.contentsOfDirectory(atPath: target.path).isEmpty)
    check(!fm.fileExists(atPath: link.settings.path))
    do {
        _ = try link.removeBackups()
        fatalError("Linked storage must not be cleaned")
    } catch ClaudeLink.LinkError.unsupported {}
}

func backupRetention() throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: home) }
    let link = ClaudeLink(home: home)
    check(try link.removeBackups() == 0)
    try fm.createDirectory(at: link.directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    func backup() -> URL {
        link.directory.appendingPathComponent("settings-before-\(UUID().uuidString).json")
    }
    let old = backup(), recent = backup(), folder = backup(), symlink = backup()
    let other = link.directory.appendingPathComponent("settings-before-personal.json")
    for url in [old, recent, other, link.snapshot, link.capture] {
        try Data("sample".utf8).write(to: url)
    }
    try fm.createDirectory(at: folder, withIntermediateDirectories: false)
    try fm.createSymbolicLink(at: symlink, withDestinationURL: other)
    try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: old.path)
    check(try link.removeBackups(olderThan: Date(timeIntervalSince1970: 2)) == 1)
    check(!fm.fileExists(atPath: old.path) && fm.fileExists(atPath: recent.path))
    check(try link.removeBackups() == 1)
    check(!fm.fileExists(atPath: recent.path))
    for url in [folder, symlink, other, link.snapshot, link.capture] {
        check(fm.fileExists(atPath: url.path))
    }
}

func edgeCases() throws {
    let result = Quota.codex(["rateLimits": [
        "primary": ["usedPercent": 0, "windowDurationMins": 300],
        "secondary": ["usedPercent": 100, "windowDurationMins": 10080]
    ]])
    check(result.map(\.display) == ["100%", "0%"])
    check(result.map(\.label) == ["5시간", "주간"])
    let wrapped = Data(#"{"quota":{"groups":[{"name":"Pro","buckets":[{"remaining_fraction":0.29},{"remaining_fraction":-1},{"remaining_amount":0}]}]}}"#.utf8)
    check(Quota.antigravity(wrapped).map(\.display) == ["29%", "0회"])
    check(Quota.antigravity(Data("error".utf8)).isEmpty)
    let fm = FileManager.default
    let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: temp) }
    let link = ClaudeLink(home: temp)
    let helper = URL(fileURLWithPath: "/usr/bin/true")
    try link.configure(helper: helper, enable: true)
    check(link.connected)
    try link.configure(helper: helper, enable: false)
    check(!link.connected)
    let invalid = Data("invalid".utf8)
    try invalid.write(to: link.settings)
    do {
        try link.configure(helper: helper, enable: true)
        fatalError("Invalid settings should be rejected")
    } catch { check(try Data(contentsOf: link.settings) == invalid) }
}

func openCodexAccounts() {
    let data = Data(#"""
    {"accounts":[
      {"provider":"openai","type":"codex","label":"Work","id":"one","quota":{"shortPercent":22,"shortWindowSeconds":18000,"shortResetAt":1800000000000,"weeklyPercent":90}},
      {"provider":"openai","type":"codex","id":"two","email":"private@example.org","active":true,"quota":{"fiveHourPercent":30,"shortPercent":46,"weeklyPercent":100}},
      {"provider":"openai","type":"codex","id":"three","quota":{"shortPercent":44,"shortWindowSeconds":7200,"weeklyPercent":38}},
      {"provider":"openai","type":"key","id":"api"},
      {"provider":"anthropic","type":"oauth","id":"four","needsReauth":true,"quota":{"fiveHourPercent":0}},
      {"provider":"google-antigravity","type":"oauth","id":"five","quota":{"customWindows":[
        {"label":"Gem (Weekly)","percent":98},{"label":"Gem","percent":20},
        {"label":"Cla","percent":35},{"label":"Cla (Weekly)","percent":40}]}}
    ]}
    """#.utf8)
    let accounts = Quota.accounts(data, agent: .codex)
    check(accounts.count == 3)
    check(accounts[0].name == "Work")
    check(accounts[0].limits.first?.reset == Date(timeIntervalSince1970: 1800000000))
    check(accounts[1].active && !accounts[1].name.contains("private"))
    check(accounts[1].limits.map(\.display) == ["70%", "0%"])
    check(Limit.primary(in: accounts[1].limits)?.display == "70%")
    check(Limit.primary(in: accounts[1].limits, preferring: .week)?.isExhausted == true)
    check(Limit.primary(in: [accounts[1].limits[0]], preferring: .week)?.period == .fiveHours)
    check(accounts[2].limits.map(\.display) == ["62%"])
    check(Limit.primary(in: accounts[2].limits)?.period == .week)
    let invalid = Quota.accounts(data, agent: .claude)
    check(invalid.count == 1 && invalid[0].needsReauth && invalid[0].limits.isEmpty)
    let groups = Quota.accounts(data, agent: .gemini)[0].limits
    check(groups.map(\.label) == ["Gemini · 주간", "Gemini · 5시간", "Claude · 5시간", "Claude · 주간"])
    check(Limit.primary(in: groups)?.display == "65%")
    check(Limit.primary(in: groups, preferring: .week) == groups[0])
    let daily = Limit("일간", remaining: 20, reset: nil)
    check(Limit.primary(in: [daily], preferring: .week) == daily)
    check(Limit.primary(in: [], preferring: .week) == nil)
    check(Quota.accounts(Data("{}".utf8), agent: .codex).isEmpty)
}

func locations() throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("Headroom test \(UUID())")
    defer { try? fm.removeItem(at: dir) }
    let bundle = dir.appendingPathComponent("OpenCodex Local.app")
    let bin = bundle.appendingPathComponent("Contents/MacOS")
    try fm.createDirectory(at: bin, withIntermediateDirectories: true)
    let plist = ["CFBundleIdentifier": "com.opencodex.desktop", "CFBundleExecutable": "opencodex-desktop"]
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        .write(to: bundle.appendingPathComponent("Contents/Info.plist"))
    let cli = bin.appendingPathComponent("ocx")
    check(OpenCodexLocation.command(at: bundle) == nil)
    try Data("test".utf8).write(to: cli)
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cli.path)
    check(OpenCodexLocation.command(at: bundle) == nil)
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
    check(OpenCodexLocation.detect(runningApp: bundle)?.path == cli.path)
    let other = dir.appendingPathComponent("opencodex")
    try fm.createSymbolicLink(at: other, withDestinationURL: cli)
    check(OpenCodexLocation.detect(runningApp: bundle, preferred: other)?.path == other.path)
    for permissions in [0o720, 0o707, 0o4700] {
        try fm.setAttributes([.posixPermissions: permissions], ofItemAtPath: cli.path)
        check(OpenCodexLocation.command(at: bundle) == nil)
        check(OpenCodexLocation.command(at: other) == nil)
    }
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
    try fm.setAttributes([.posixPermissions: 0o777], ofItemAtPath: bin.path)
    check(OpenCodexLocation.command(at: other) == nil)
    do {
        _ = try Client.accounts(.codex, command: other)
        fatalError("A cached command must be checked again before launch")
    } catch QueryError.missing {}
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: bin.path)
    check(OpenCodexLocation.detect(preferred: bundle)?.path == cli.path)
    check(OpenCodexLocation.command(at: URL(fileURLWithPath: "/bin/sh")) == nil)
    check(OpenCodexLocation.detect(preferred: dir.appendingPathComponent("missing")) == nil)
    let folder = dir.appendingPathComponent("ocx")
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    check(OpenCodexLocation.command(at: folder) == nil)
    check(!CLITrust.directory("relative/bin"))
    check(!CLITrust.directory(dir.path + ":/usr/bin"))
}

func accountIdentity() {
    let first = #"{"provider":"openai","type":"codex","id":"__main__","email":"a**@example.org","plan":"plus","quota":{"weeklyPercent":10}}"#
    let second = #"{"provider":"openai","type":"codex","id":"b","label":"Studio","logLabel":"pabc123","active":true,"quota":{"weeklyPercent":1}}"#
    let list = Data(#"{"accounts":[\#(first),\#(second)]}"#.utf8)
    func selected(_ id: String) -> Data {
        Data(#"{"provider":"openai","type":"codex","activeId":\#(id)}"#.utf8)
    }
    let main = Quota.accounts(list, agent: .codex, current: { selected(#""__main__""#) })
    check(main.map(\.active) == [true, false])
    check(main[0].name == "Codex 앱 · a** · plus")
    check(Quota.accounts(list, agent: .codex, current: { selected("null") }).allSatisfy { !$0.active })
    check(Quota.accounts(list, agent: .codex, current: { selected(#""removed""#) }).allSatisfy { !$0.active })
    check(Quota.accounts(list, agent: .codex, current: { Data("{}".utf8) }).last?.active == true)
    let direct = Data(#"{"accounts":[\#(second),\#(first)],"notes":["openai is in direct mode — the selection takes effect when pool mode is enabled"]}"#.utf8)
    let login = Quota.accounts(direct, agent: .codex, current: { fatalError() }, timeline: { fatalError() })
    check(login.map(\.active) == [false, true])
    let duplicate = second.replacingOccurrences(of: #""id":"b""#, with: #""id":"c""#)
    let ambiguous = Quota.accounts(Data(#"{"accounts":[\#(second),\#(duplicate)]}"#.utf8), agent: .codex)
    let reversed = Quota.accounts(Data(#"{"accounts":[\#(duplicate),\#(second)]}"#.utf8), agent: .codex)
    check(ambiguous.allSatisfy { !$0.active })
    check(ambiguous[0].name != ambiguous[1].name && ambiguous[0].name == reversed[1].name)
    let now = Int(Date().timeIntervalSince1970)
    let end = now - now % 60 + 60
    func timeline(_ label: String, _ other: Int = 0, offset: Int = 0, incomplete: Bool = false) -> Data {
        Data(#"""
        {"metric":"total","aggregation":"sum","grouping":"modelAccount","end":\#(end + offset),"buckets":2,
         "bucketSeconds":60,"truncated":\#(incomplete),"missingMeasurements":0,"series":[
          {"provider":"openai","accountLogLabel":"\#(label)","points":[0,32]},
          {"provider":"openai","accountLogLabel":"pabc123","points":[15,\#(other)]},
          {"provider":"anthropic","accountLogLabel":"other","points":[0,30]}]}
        """#.utf8)
    }
    let traffic = Quota.accounts(list, agent: .codex, timeline: { timeline("main") })
    check(traffic[0].recentUse != nil && traffic[1].active && traffic[1].recentUse == nil)
    for data in [timeline("main", 1), timeline("main", offset: -600), timeline("main", incomplete: true),
                 timeline("unknown"), timeline("p999999"), Data("{}".utf8)] {
        check(Quota.accounts(list, agent: .codex, timeline: { data }).allSatisfy { $0.recentUse == nil })
    }
    let spent = Quota.accounts(Data(String(decoding: list, as: UTF8.self)
        .replacingOccurrences(of: "Percent\":10", with: "Percent\":12").utf8), agent: .codex)
    check(spent[0].decreased(since: main[0]) && !spent[0].decreased(since: main[1]))
    check(!main[0].decreased(since: spent[0]))
}

func paceReference() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let reset = now.addingTimeInterval(3 * 3600)
    let session = Limit("5시간", remaining: 15, reset: reset)
    check(session.paceFraction(.used, at: now) == 0.4)
    check(session.paceFraction(.remaining, at: now) == 0.6)
    check(session.paceFraction(.used, at: now.addingTimeInterval(-7200)) == 0)
    check(session.paceFraction(.remaining, at: now.addingTimeInterval(-7200)) == 1)
    check(session.paceFraction(.used, at: now.addingTimeInterval(-7201)) == nil)
    check(session.paceFraction(.remaining, at: reset) == nil)
    check(session.paceFraction(.used, at: reset.addingTimeInterval(1)) == nil)

    let week = Limit("Gemini · 주간", remaining: 0, reset: now.addingTimeInterval(42 * 3600))
    check(week.paceFraction(.remaining, at: now) == 0.25)
    check(week.paceFraction(.used, at: now) == 0.75)
    let daily = Quota.codex(["rateLimits": ["primary": [
        "usedPercent": 20, "windowDurationMins": 1440, "resetsAt": Int(reset.timeIntervalSince1970)
    ]]])
    check(daily.first?.paceFraction(.remaining, at: now) == 0.125)
    check(Limit("주간", remaining: 25, reset: nil).paceFraction(.used, at: now) == nil)
    check(Limit("5시간", remaining: nil, count: 12, reset: reset).paceFraction(.used, at: now) == nil)
    check(Limit("지출 한도", remaining: 25, reset: reset).paceFraction(.used, at: now) == nil)
}

func resetCountdown() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func remaining(_ seconds: TimeInterval, _ percent: Double = 0) -> String? {
        Limit("5시간", remaining: percent, reset: now.addingTimeInterval(seconds)).waitTime(at: now)
    }
    check(remaining(1) == "1m")
    check(remaining(3_540) == "59m")
    check(remaining(3_599) == "60m")
    check(remaining(3_600) == "1h 0m")
    check(remaining(4_200) == "1h 10m")
    check(remaining(86_340) == "23h 59m")
    check(remaining(86_399) == "24h 0m")
    check(remaining(86_400) == "1d 0h")
    check(remaining(89_999) == "1d 0h")
    check(remaining(176_400) == "2d 1h")
    check(Limit("주간", remaining: nil, count: 0, reset: now.addingTimeInterval(4_200)).waitTime(at: now) == "1h 10m")
    check(remaining(0) == nil && remaining(-60) == nil)
    check(remaining(300, 0.1) == nil)
    check(Limit("주간", remaining: 0, reset: nil).waitTime(at: now) == nil)
    func compact(_ label: String, _ seconds: TimeInterval) -> String? {
        Limit(label, remaining: 40, reset: now.addingTimeInterval(seconds)).compactReset(at: now)
    }
    check(compact("5시간", 8_640) == "2h 24m" && compact("Gemini · 5시간", 18_000) == "5h 0m")
    check(compact("5시간", 1) == "1m" && compact("5시간", 3_599) == "60m")
    check(compact("5시간", 3_600) == "1h 0m")
    check(compact("주간", 327_000) == "3d 18h" && compact("Gemini · 주간", 604_800) == "7d 0h")
    check(compact("주간", 18_000) == "5h 0m" && compact("주간", 1_500) == "25m")
    check(compact("주간", 86_340) == "23h 59m" && compact("주간", 86_399) == "24h 0m")
    check(compact("주간", 86_400) == "1d 0h" && compact("주간", 89_999) == "1d 0h")
    check(compact("일간", 18_000) == "5h 0m" && compact("지출 한도", 176_400) == "2d 1h")
    check(compact("5시간", 0) == nil && compact("주간", -60) == nil)
    check(Limit("5시간", remaining: 40, reset: nil).compactReset(at: now) == nil)
}

func integration() throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: home) }
    let bin = home.appendingPathComponent(".local/bin")
    try fm.createDirectory(at: bin, withIntermediateDirectories: true)
    func fixture(_ name: String, _ script: String) throws {
        let file = bin.appendingPathComponent(name)
        try Data(("#!/bin/sh\nset -eu\n" + script).utf8).write(to: file)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
    }
    try fixture("codex", #"""
    test -z "${HEADROOM_TEST_SECRET-}${NODE_OPTIONS-}${OPENAI_API_KEY-}"
    test -n "$HOME"
    case ":$PATH:" in *":$HOME/untrusted:"*) exit 1;; esac
    test "$1" = app-server
    read -r init
    printf '%s\n' '{"id":1,"result":{}}'
    read -r initialized
    read -r query
    printf '%s\n' "$query" | /usr/bin/grep -q 'account/rateLimits/read'
    printf '{"method":"notice","padding":"%040000d"}\n' 0
    printf '%s\n' '{"method":"notice"}' '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":23,"windowDurationMins":300}}}}'
    """#)
    try fixture("ocx", #"""
    if [ "$1 $2" = "companion timeline" ]; then
        test "$*" = "companion timeline --hours 6 --bucket-minutes 1 --grouping modelAccount --metric total --aggregation sum --json"
        now=$("/bin/date" +%s)
        end=$((now - now % 60 + 60))
        printf '{"metric":"total","aggregation":"sum","grouping":"modelAccount","end":%s,"buckets":1,"bucketSeconds":60,"truncated":false,"missingMeasurements":0,"series":[{"provider":"openai","accountLogLabel":"main","points":[11]}]}\n' "$end"
        exit 0
    fi
    if [ "$2" = current ]; then
        test "$1 $2 $3 $4" = "account current openai --json"
        printf '%s\n' '{"provider":"openai","type":"codex","activeId":"__main__","account":{"id":"__main__"}}'
        exit 0
    fi
    test "$1 $2 $4 $5" = "account list --quota --json"
    if [ "$3" = openai ]; then
        printf '%s\n' '{"accounts":[{"id":"__main__","provider":"openai","type":"codex","quota":{"fiveHourPercent":5,"weeklyPercent":98}},{"id":"second","provider":"openai","type":"codex","active":true,"quota":{"fiveHourPercent":60}}]}'
        exit 0
    fi
    case "$3" in
      anthropic|google-antigravity) kind=oauth ;;
      *) exit 1 ;;
    esac
    printf '{"accounts":[{"id":"main","provider":"%s","type":"%s","active":true,"quota":{"fiveHourPercent":5,"weeklyPercent":98}}]}\n' "$3" "$kind"
    """#)
    // The desktop-only layout must work without PATH and ahead of a stale CLI shim.
    let app = home.appendingPathComponent("Applications/OpenCodex.app")
    let bundleBin = app.appendingPathComponent("Contents/MacOS")
    try fm.createDirectory(at: bundleBin, withIntermediateDirectories: true)
    let plist = ["CFBundleIdentifier": "com.opencodex.desktop", "CFBundleExecutable": "opencodex-desktop"]
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        .write(to: app.appendingPathComponent("Contents/Info.plist"))
    try fm.moveItem(at: bin.appendingPathComponent("ocx"), to: bundleBin.appendingPathComponent("ocx"))
    try fixture("ocx", #"printf '{"accounts":[]}'"#)
    try fixture("agy", #"""
    test "$1 $2" = "usage --json"
    printf '%s\n' '{"groups":[{"name":"Gemini","buckets":[{"window":"5h","remaining_fraction":0.4}]}]}'
    """#)
    let link = ClaudeLink(home: home)
    try fm.createDirectory(at: link.settings.deletingLastPathComponent(), withIntermediateDirectories: true)
    let config = Data(#"{"statusLine":{"type":"command","command":"cat"}}"#.utf8)
    try config.write(to: link.settings)
    try link.configure(helper: URL(fileURLWithPath: ".build/debug/Capture"), enable: true)
    let root = try JSONSerialization.jsonObject(with: Data(contentsOf: link.settings)) as! [String: Any]
    let command = (root["statusLine"] as! [String: String])["command"]!
    let payload = #"{"private":"not-for-cache","rate_limits":{"seven_day":{"used_percentage":10}}}"#
    let child = Process()
    child.environment = ["HOME": home.path, "CFFIXED_USER_HOME": home.path, "PATH": "/usr/bin:/bin"]
    child.executableURL = URL(fileURLWithPath: "/bin/sh")
    child.arguments = ["-c", "printf '%s' '" + payload + "' | " + command]
    let output = Pipe()
    child.standardOutput = output
    try child.run()
    child.waitUntilExit()
    check(child.terminationStatus == 0)
    check(output.fileHandleForReading.readDataToEndOfFile() == Data(payload.utf8))
    check(link.read()?.limits.first?.display == "90%")
    let standalone = Process()
    standalone.environment = child.environment
    standalone.executableURL = link.capture
    let input = Pipe(), display = Pipe()
    standalone.standardInput = input
    standalone.standardOutput = display
    try standalone.run()
    try input.fileHandleForWriting.write(contentsOf: Data(payload.utf8))
    try input.fileHandleForWriting.close()
    standalone.waitUntilExit()
    check(standalone.terminationStatus == 0)
    check(display.fileHandleForReading.readDataToEndOfFile() == Data("Headroom · 주간 90% 남음\n".utf8))
    let probe = Process()
    let unsafe = home.appendingPathComponent("untrusted")
    try fm.createDirectory(at: unsafe, withIntermediateDirectories: false)
    try fm.setAttributes([.posixPermissions: 0o777], ofItemAtPath: unsafe.path)
    probe.environment = child.environment!.merging([
        "HEADROOM_TEST_SECRET": "fixture", "NODE_OPTIONS": "fixture", "OPENAI_API_KEY": "fixture",
        "PATH": unsafe.path + ":/usr/bin:/bin"
    ]) { _, new in new }
    probe.executableURL = URL(fileURLWithPath: CommandLine.arguments.contains("--memory") ? ".build/memory" : CommandLine.arguments[0])
    probe.arguments = ["--fixtures", home.path]
    try probe.run()
    probe.waitUntilExit()
    if probe.terminationStatus != 0 { exit(1) }
}

if CommandLine.arguments.contains("--memory") {
    try integration()
    exit(0)
}

if CommandLine.arguments.contains("--fixtures") {
    check(FileManager.default.homeDirectoryForCurrentUser.path == CommandLine.arguments[2])
    check(try Client.query(.codex).limits.first?.display == "77%")
    check(try Client.query(.gemini).limits.first?.display == "40%")
    check(try Client.query(.claude).limits.first?.display == "90%")
    let descriptors = try FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count
    for agent in Agent.allCases {
        guard let accounts = try? Client.accounts(agent) else {
            print("FAIL: Headroom did not use the bundled OpenCodex executable")
            exit(1)
        }
        check(accounts.count == (agent == .codex ? 2 : 1))
        check(accounts.filter(\.active).map(\.id) == [agent == .codex ? "__main__" : "main"])
        check((accounts[0].recentUse != nil) == (agent == .codex))
        check(accounts[0].limits.map(\.display) == ["95%", "2%"])
    }
    check(try FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count <= descriptors)
    exit(0)
}

codexWeeklyOnly()
claudePercentages()
splitCLIResponse()
try cliCleanup()
modelGroups()
usageDisplay()
try reversibleLink()
try rejectLinkedStorage()
try backupRetention()
try edgeCases()
try integration()
openCodexAccounts()
try locations()
paceReference()
resetCountdown()
accountIdentity()
print("16 checks passed")
if CommandLine.arguments.contains("--live") {
    for agent in Agent.allCases {
        do {
            let accounts = try Client.accounts(agent)
            print(agent.rawValue, accounts.count, "accounts", accounts.filter(\.needsReauth).count, "reauth")
            for account in accounts where account.active {
                print("active", account.limits.map { $0.label + " " + $0.display })
            }
        } catch QueryError.empty { print(agent.rawValue, "no accounts") }
    }
}

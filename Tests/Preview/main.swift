import AppKit
import ServiceManagement
import SwiftUI
import Usage

let app = NSApplication.shared
if CommandLine.arguments.contains("--other-window") {
    app.setActivationPolicy(.accessory)
    app.finishLaunching()
    let cover = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 740),
                         styleMask: [.titled], backing: .buffered, defer: false)
    cover.title = "Window ordering test"
    cover.level = .floating
    cover.center()
    cover.makeKeyAndOrderFront(nil)
    cover.orderFrontRegardless()
    app.activate()
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    FileHandle.standardOutput.write(Data(String(cover.windowNumber).utf8))
    withExtendedLifetime(cover) { RunLoop.main.run(until: Date().addingTimeInterval(20)) }
    exit(0)
}
if Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil {
    precondition(Bundle.main.bundleIdentifier?.hasPrefix("local.headroom.preview.") == true)
    let updates = Updates.shared
    updates.start()
    precondition(updates.problem == nil && updates.canCheck)
    precondition(updates.automaticChecks && !updates.automaticInstall)
    updates.setAutomaticInstall(true)
    precondition(updates.automaticInstall)
    updates.setAutomaticInstall(false)
    updates.setAutomaticChecks(false)
    precondition(!updates.automaticChecks && !updates.automaticInstall)
    updates.setAutomaticChecks(true)
    precondition(updates.automaticChecks)
    print("Sparkle startup, initial defaults and preference changes passed")
} else {
    Updates.shared.start()
    precondition(!Updates.shared.canCheck && Updates.shared.problem != nil)
}
let testDomain = "headroom.tests." + UUID().uuidString
let testDefaults = UserDefaults(suiteName: testDomain)!
defer { testDefaults.removePersistentDomain(forName: testDomain) }
var model = Dashboard(start: false, defaults: testDefaults)
precondition(model.backupDays == 30)
model.backupDays = 7
precondition(Dashboard(start: false, defaults: testDefaults).backupDays == 7)
testDefaults.set(-1, forKey: "backupDays")
precondition(Dashboard(start: false, defaults: testDefaults).backupDays == 30)
model.backupDays = 30
model.locateOpenCodex()
let date = Date()
let reset = Int(date.timeIntervalSince1970)
let codexData = Data(#"""
{"accounts":[
    {"id":"__main__","provider":"openai","type":"codex","label":"Personal","quota":{"fiveHourPercent":45,"weeklyPercent":28}},
    {"id":"b","provider":"openai","type":"codex","label":"Studio","active":true,"quota":{"fiveHourPercent":22,"weeklyPercent":54,"fiveHourResetAt":\#(reset+8640),"weeklyResetAt":\#(reset+327000)}}
]}
"""#.utf8)
let codex = Quota.accounts(codexData, agent: .codex)
model.setAccounts(codex, for: .codex)
precondition(model.primary(.codex)?.display == "78%")
model.pick("__main__", for: .codex)
precondition(model.primary(.codex)?.display == "55%")
model.setAccounts(codex.reversed(), for: .codex)
precondition(model.account(.codex)?.id == "__main__")
model.pick(nil, for: .codex)
precondition(model.account(.codex)?.id == "b")
let noCurrent = Quota.accounts(codexData, agent: .codex, current: {
    Data(#"{"provider":"openai","type":"codex","activeId":null}"#.utf8)
})
model.setAccounts(noCurrent, for: .codex)
precondition(model.account(.codex) == nil && model.primary(.codex) == nil)
model.pick("b", for: .codex)
precondition(model.primary(.codex)?.display == "78%")
model.setAccounts(Array(noCurrent.prefix(1)), for: .codex)
precondition(model.pinned[.codex] == nil && model.primary(.codex)?.display == "55%")
let end = reset - reset % 60 + 60
let recent = Quota.accounts(codexData, agent: .codex, timeline: {
    Data(#"""
    {"metric":"total","aggregation":"sum","grouping":"modelAccount","bucketSeconds":60,"buckets":1,
     "end":\#(end),"truncated":false,"missingMeasurements":0,
     "series":[{"provider":"openai","accountLogLabel":"main","points":[12]}]}
    """#.utf8)
})
model.setAccounts(recent.reversed(), for: .codex)
precondition(model.primary(.codex)?.display == "55%" && model.account(.codex)?.active == false)
model.pick("b", for: .codex)
precondition(model.primary(.codex)?.display == "78%")
model.pick(nil, for: .codex)
model.setAccounts(codex, for: .codex)
model.setAccounts(Quota.accounts(Data(#"""
{"accounts":[{"id":"c","provider":"anthropic","type":"oauth","active":true,"quota":{"fiveHourPercent":91,"weeklyPercent":29,"fiveHourResetAt":\#(reset+1500),"weeklyResetAt":\#(reset+162000)}}]}
"""#.utf8), agent: .claude), for: .claude)
model.setAccounts(Quota.accounts(Data(#"""
{"accounts":[{"id":"d","provider":"google-antigravity","type":"oauth","active":true,"quota":{"customWindows":[{"label":"Gem","percent":8,"resetAt":\#(reset+5100)},{"label":"Gem (Weekly)","percent":33,"resetAt":\#(reset+270000)}]}}]}
"""#.utf8), agent: .gemini), for: .gemini)
precondition(model.menuValues.map { $0.text } == ["78%", "9%", "92%"])
precondition(MenuValue(.claude, limit: model.primary(.claude), now: date).reset == "25m")
precondition(model.menuValues.allSatisfy { $0.reset?.hasSuffix("m") == true && $0.description.hasSuffix("후 초기화") })
precondition(model.displayMode == .remaining)
precondition(model.preferredPeriod == .fiveHours)
precondition(Mark.status([]).isTemplate && !Mark.menu.isTemplate)
let status = Mark.status(model.menuValues)
precondition(status.isTemplate && status.accessibilityDescription?.contains("Codex 78% 남음") == true)
// Two-line entries should keep the same footprint as digits and time units change.
let shortUsage = MenuValue(.codex, limit: Limit("5시간", remaining: 9, reset: date.addingTimeInterval(300)), now: date)
let fullUsage = MenuValue(.codex, limit: Limit("5시간", remaining: 100, reset: date.addingTimeInterval(86_340)), now: date)
let columnSize = Mark.status([shortUsage]).size
precondition(columnSize.height == 20 && Mark.status([fullUsage]).size == columnSize)
for seconds in [11 * 3600 + 11 * 60, 20 * 3600 + 50 * 60] {
    let limit = Limit("주간", remaining: 100, reset: date.addingTimeInterval(TimeInterval(seconds)))
    precondition(Mark.status([MenuValue(.claude, limit: limit, now: date, stale: true)]).size == columnSize)
}
precondition(model.menuValues.allSatisfy { Mark.status([$0]).size == columnSize })
let longCount = Limit("모델 한도", remaining: nil, count: 12345, reset: date.addingTimeInterval(300))
precondition(Mark.status([MenuValue(.gemini, limit: longCount, now: date)]).size.width > columnSize.width)
model.displayMode = .used
precondition(model.menuValues.map(\.text) == ["22%", "91%", "8%"])
precondition(Dashboard(start: false, defaults: testDefaults).displayMode == .used)
precondition(Mark.status(model.menuValues).accessibilityDescription?.contains("Codex 22% 사용") == true)
let countOnly = Limit("모델 한도", remaining: nil, count: 12, reset: nil)
precondition(countOnly.detail(.used) == "12회 남음")
precondition(MenuValue(.gemini, limit: countOnly, now: date, mode: .used).description == "Antigravity 12회 남음")
model.displayMode = .remaining
for agent in Agent.allCases {
    precondition(agent.artwork(dark: false).isValid && agent.artwork(dark: true).isValid)
}
let zero = Limit("주간", remaining: 0, reset: date.addingTimeInterval(3600))
let countdown = MenuValue(.codex, limit: zero, now: date)
precondition(Mark.status([countdown]).size == columnSize)
precondition(countdown.weekly && countdown.countdown && countdown.text == "소진")
precondition(countdown.reset == "1h 0m" && countdown.description == "Codex 주간 소진 · 1시간 후 초기화")
precondition(MenuValue(.codex, limit: zero, now: date, mode: .used) == countdown)
let longWait = Limit("주간", remaining: 0, reset: date.addingTimeInterval(91_800))
let staleWait = MenuValue(.codex, limit: longWait, now: date, stale: true)
precondition(staleWait.text == "소진*" && staleWait.reset == "1d 1h")
let weeklyBalance = Limit("주간", remaining: 40, reset: date.addingTimeInterval(18_600))
let weeklyValue = MenuValue(.codex, limit: weeklyBalance, now: date)
precondition(weeklyValue.text == "40%" && weeklyValue.reset == "5h 10m")
let missing = MenuValue(.codex, limit: Limit("주간", remaining: 0, reset: nil), now: date)
precondition(missing.weekly && !missing.countdown && missing.text == "0%")
precondition(missing.reset == nil)
let staleFull = MenuValue(.claude, limit: Limit("5시간", remaining: 100, reset: nil), now: date, stale: true)
precondition(staleFull.text == "100%*")
for value in [weeklyValue, staleWait, missing, staleFull, MenuValue(.gemini, limit: nil, now: date)] {
    precondition(Mark.status([value]).size == columnSize)
}
let live = CommandLine.arguments.contains("--live")
if !live {
    let panel = Panel(model: model) {}
    let accounts = panel.accountMenu(.codex, codex)
    precondition(accounts.items.count == 4 && accounts.items[0].state == .on && accounts.items[1].isSeparatorItem)
    accounts.performActionForItem(at: 2)
    precondition(model.pinned[.codex] == codex[0].id)
    let pinned = panel.accountMenu(.codex, codex)
    precondition(pinned.items[0].state == .off && pinned.items[2].state == .on)
    pinned.performActionForItem(at: 0)
    precondition(model.pinned[.codex] == nil)

    let session = panel.session
    let placement = MenuPlacement(visible: NSRect(x: 0, y: 0, width: 1280, height: 720),
                                  anchor: NSRect(x: 640, y: 720, width: 10, height: 24))
    var changes = 0
    let token = session.objectWillChange.sink { changes += 1 }
    session.connect(model, at: placement)
    session.expanded = true
    let visible = changes
    model.now = Date()
    precondition(changes == visible + 1)
    session.disconnect()
    session.unloadContent()
    let hidden = changes
    model.now = Date()
    precondition(changes == hidden, "Closed menus must stop observing the dashboard")
    precondition(!session.showsContent && session.placement == nil)
    session.connect(model, at: placement)
    precondition(session.showsContent && !session.expanded)
    token.cancel()
} else {
    model = Dashboard(start: false, defaults: testDefaults)
    model.refresh()
    let deadline = Date().addingTimeInterval(45)
    while !model.loading.isEmpty && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }
    precondition(model.loading.isEmpty)
    print("OpenCodex:", Agent.allCases.map { model.pools[$0]?.count ?? 0 })
}
@MainActor func capture<V: View>(_ content: V, file: String) throws {
    let view = NSHostingView(rootView: content)
    view.frame.size = view.fittingSize
    try capture(view, file: file)
}

@MainActor func capture(_ view: NSView, file: String) throws {
    view.layoutSubtreeIfNeeded()
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    let png = rep.representation(using: .png, properties: [:])!
    try png.write(to: URL(fileURLWithPath: ".build/\(file).png"))
}

for scheme in [ColorScheme.light, .dark] {
    app.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
    let panel = VStack(spacing: 0) {
        Image(nsImage: Mark.status(model.menuValues))
            .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 14).frame(height: 29)
            .background(scheme == .dark ? Color(white: 0.08) : Color(white: 0.89))
        Panel(model: model) {}
    }.frame(width: 374).environment(\.colorScheme, scheme)
    let name = (live ? "live-" : "") + "\(scheme)"
    try capture(panel, file: name)
    try capture(SettingsPanel(model: model, maxHeight: 720), file: "settings-" + name)
}

if !live {
    model.preferredPeriod = .week
    precondition(Dashboard(start: false, defaults: testDefaults).preferredPeriod == .week)
    precondition(model.menuValues.map(\.text) == ["46%", "71%", "67%"])
    precondition(model.menuValues.allSatisfy(\.weekly))
    let weeklyPanel = Panel(model: model) {}
    precondition(weeklyPanel.accountMenu(.codex, codex).items[2].title.hasSuffix("🗓 72%  5시간 55%"))
    try capture(weeklyPanel.environment(\.colorScheme, .dark), file: "weekly")
    model.displayMode = .used
    precondition(model.menuValues.map(\.text) == ["54%", "29%", "33%"])
    model.preferredPeriod = .fiveHours
    try capture(Panel(model: model) {}.environment(\.colorScheme, .dark), file: "used")
    model.displayMode = .remaining
    let limited = Panel(model: model, maxHeight: 360) {}
    let shortView = NSHostingView(rootView: limited.fixedSize())
    precondition(shortView.fittingSize.height <= 360 && shortView.fittingSize.height > 300)
    let shortSettings = SettingsPanel(model: model, maxHeight: 360)
    precondition(shortSettings.frame.height == 360 && shortSettings.hasVerticalScroller)
    let form = shortSettings.documentView!
    form.scroll(NSPoint(x: 0, y: form.frame.height - 360))
    precondition(shortSettings.documentVisibleRect.maxY == form.frame.height)
    // Never register the preview or change the user's login items.
    final class TestLoginItem: LoginItem {
        var status = SMAppService.Status.notRegistered
        var needsApproval = false
        func register() throws {
            precondition(status == .notRegistered)
            if needsApproval {
                status = .requiresApproval
                throw CocoaError(.fileWriteNoPermission)
            }
            status = .enabled
        }
        func unregister() throws {
            precondition(status == .enabled)
            status = .notRegistered
        }
    }
    let item = TestLoginItem()
    let tallSettings = SettingsPanel(model: model, maxHeight: 1200, loginItem: item)
    precondition(!tallSettings.hasVerticalScroller && tallSettings.frame.height == form.frame.height)
    precondition(tallSettings.frame.height > 450 && tallSettings.frame.height < 1200)
    let header = tallSettings.documentView!.subviews.compactMap { $0 as? NSButton }
    let login = header.first { $0.title == "로그인 시 자동으로 열기" }!
    let approval = header.first { $0.title == "시스템 설정에서 허용…" }!
    precondition(item.status == .notRegistered && login.state == .off && approval.isHidden)
    login.performClick(nil)
    precondition(item.status == .enabled && login.state == .on)
    login.performClick(nil)
    precondition(item.status == .notRegistered && login.state == .off)
    item.needsApproval = true
    login.performClick(nil)
    precondition(login.state == .off && !login.isEnabled && !approval.isHidden)
    precondition(!login.frame.intersects(approval.frame))
    try capture(tallSettings, file: "settings-approval")
    item.status = .enabled
    tallSettings.refreshLoginItem()
    precondition(login.state == .on && login.isEnabled && approval.isHidden)
    tallSettings.disconnect()
    item.status = .notRegistered
    tallSettings.connect(maxHeight: 1200)
    precondition(login.state == .off)
    print("Login item registration, removal, approval and external changes passed")
    try capture(limited.environment(\.colorScheme, .dark), file: "compact")
    let suiteName = "headroom.preview." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let filtered = Dashboard(start: false, defaults: defaults)
    filtered.readings = model.readings
    filtered.selected = .gemini
    filtered.setVisible(false, for: .gemini)
    precondition(filtered.selected == nil && filtered.menuValues.map(\.agent) == [.codex, .claude])
    let restored = Dashboard(start: false, defaults: defaults)
    precondition(restored.visibleAgents == [.codex, .claude])
    try capture(Panel(model: filtered) {}, file: "two-agents")
    for agent in Agent.allCases { filtered.setVisible(false, for: agent) }
    precondition(filtered.visibleAgents.isEmpty && filtered.menuValues.isEmpty)
    try capture(Panel(model: filtered) {}, file: "all-hidden")
    filtered.setVisible(true, for: .claude)
    precondition(filtered.menuValues.map(\.agent) == [.claude])
    filtered.setVisible(false, for: .claude)
    filtered.refresh()
    precondition(filtered.loading.isEmpty)
    print("Height cap, visibility, menu filtering and persistence passed")
    model.now = date
    model.setAccounts(recent, for: .codex)
    try capture(Panel(model: model) {}.environment(\.colorScheme, .dark), file: "accounts")
    model.pick("b", for: .codex)
    try capture(Panel(model: model) {}.environment(\.colorScheme, .dark), file: "pinned")
    model.pick(nil, for: .codex)
    model.setAccounts(noCurrent, for: .codex)
    try capture(Panel(model: model) {}.environment(\.colorScheme, .dark), file: "unresolved")
    model.setAccounts(codex, for: .codex)
    model.readings[.codex] = Reading([Limit("주간", remaining: 95, reset: date.addingTimeInterval(234000))], date: date)
    model.readings[.claude] = Reading([Limit("5시간", remaining: 0, reset: date.addingTimeInterval(4200)),
                                      Limit("주간", remaining: 54, reset: date.addingTimeInterval(90900))], date: date)
    let values = model.menuValues
    precondition(values[0].weekly && !values[0].countdown && values[0].text == "95%")
    precondition(values[0].reset == "2d 17h" && values[1].reset == "1h 10m")
    precondition(values[1].countdown && values[1].text == "소진")
    precondition(Mark.status(values).size == status.size)
    try capture(VStack(spacing: 0) {
        Image(nsImage: Mark.status(values)).frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, 14).frame(height: 29).background(Color(white: 0.08))
        Panel(model: model) {}
    }.frame(width: 374).environment(\.colorScheme, .dark), file: "limits")
}

// Only send events to the preview process, never the system mouse.
@MainActor func clickMenu(close: Bool = false) {
    guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView?.bounds.width == 374 }),
          let view = window.contentView else { fatalError("Cannot find the menu panel") }
    let y = close ? view.bounds.height - 38 : 23
    let point = view.convert(NSPoint(x: close ? 345 : 52, y: view.isFlipped ? view.bounds.height - y : y), to: nil)
    func click(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    }
    window.makeKey()
    let down = click(.leftMouseDown)
    NSApp.postEvent(click(.leftMouseUp), atStart: true)
    NSApp.sendEvent(down)
    if let up = NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .default, dequeue: true) {
        NSApp.sendEvent(up)
    }
}

if CommandLine.arguments.contains("--window-test") {
    let controller = MenuController(model: model)
    app.setActivationPolicy(.accessory)
    app.delegate = controller
    app.finishLaunching()
    app.activate()
    controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    // A test process can have no allocated space in the system menu bar.
    // Use a visible host for the same popover action in that case.
    let host = NSWindow(contentRect: NSRect(x: 120, y: 480, width: 100, height: 28),
                        styleMask: [.titled], backing: .buffered, defer: false)
    host.isReleasedWhenClosed = false
    let button = NSButton(title: "Headroom", target: controller, action: #selector(MenuController.toggleMenu(_:)))
    host.contentView = button
    host.orderFrontRegardless()
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    func reopen() {
        button.performClick(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        precondition(controller.isMenuVisible)
    }

    if !live && CommandLine.arguments.contains("--menu-memory") {
        // Only inspect this fixture process. Never collect allocation contents.
        func menuAllocations() throws -> [String: Int] {
            let tool = Process()
            tool.executableURL = URL(fileURLWithPath: "/usr/bin/heap")
            tool.arguments = ["-q", "-s", "--noContent", String(getpid())]
            let pipe = Pipe()
            tool.standardOutput = pipe
            try tool.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            tool.waitUntilExit()
            precondition(tool.terminationStatus == 0)
            // heap includes CGSBacktrace in the name of a C++ shared pointer.
            var counts = ["CGSBacktrace": 0]
            for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
                let columns = line.split(whereSeparator: \.isWhitespace)
                guard columns.count >= 4, let count = Int(columns[0]) else { continue }
                if columns[3] == "NSKeyValueDependency" || columns[3] == "NSKeyValueDependencyContext" {
                    counts[String(columns[3]), default: 0] += count
                } else if line.contains("CGSBacktrace") {
                    counts["CGSBacktrace", default: 0] += count
                }
            }
            precondition(counts.count == 3, "heap did not report the expected macOS observation classes")
            return counts
        }

        func heapBytes() -> Int {
            var stats = malloc_statistics_t()
            malloc_zone_statistics(nil, &stats)
            return stats.size_in_use
        }

        func cycle(_ count: Int) throws -> (pending: Int, heap: Int, objects: [String: Int]) {
            for i in 1...count {
                autoreleasepool {
                    let refreshing = i.isMultiple(of: 2)
                    model.setAccounts(refreshing ? codex : Array(codex.prefix(1)), for: .codex)
                    if refreshing { model.loading = [.codex] }
                    controller.toggleMenu(button)
                    RunLoop.main.run(until: Date().addingTimeInterval(0.06))
                    precondition(controller.isMenuVisible)
                    model.loading = []
                    RunLoop.main.run(until: Date().addingTimeInterval(0.03))
                    controller.closeMenu()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.06))
                    precondition(!controller.isMenuVisible)
                }
            }
            let pending = heapBytes()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            // Sample before launching heap and drain its output before the next run.
            let settled = heapBytes()
            let objects = try autoreleasepool { try menuAllocations() }
            return (pending, settled, objects)
        }

        let before = try cycle(10)
        let after = try cycle(50)
        let growth = after.heap - before.heap
        print("Heap after 10 and 60 menu cycles: \(before.heap) → \(after.heap) B (\(growth) B)")
        print("Heap released after last close: \(after.pending - after.heap) B")
        precondition(growth <= 256 * 1024, "Closed-menu heap grew by more than 256 KiB over 50 reopens")
        precondition(after.heap < min(before.pending, after.pending), "Release the temporary menu content after a burst")
        for (name, count) in before.objects {
            print("\(name) after 10 and 60 menu cycles: \(count) → \(after.objects[name]!)")
            precondition(after.objects[name]! <= count, "\(name) grew after warm-up")
        }
    }

    // Compare only the two test processes, even if a system overlay covers the screen.
    app.deactivate()
    let coverProcess = Process()
    coverProcess.executableURL = Bundle.main.executableURL
    coverProcess.arguments = ["--other-window"]
    let pipe = Pipe()
    coverProcess.standardOutput = pipe
    try coverProcess.run()
    let coverID = Int(String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self))!
    func orderRelativeToCover(_ window: NSWindow) -> [Int] {
        let windows = NSWindow.windowNumbers(options: .allApplications) ?? []
        return windows.map(\.intValue).filter { $0 == window.windowNumber || $0 == coverID }
    }
    precondition(orderRelativeToCover(host) == [coverID, host.windowNumber])

    var settingsTimes: [Double] = []
    weak var menuView: NSView?
    func exerciseSettings() -> (NSWindow, NSWindow) {
        let popup = autoreleasepool { () -> NSWindow in
            reopen()
            guard let popup = app.windows.first(where: { $0.isVisible && $0.contentView?.bounds.width == 374 }) else { fatalError("Missing menu") }
            if let menuView {
                precondition(popup.contentView === menuView, "Reuse the menu host")
            } else {
                menuView = popup.contentView
            }
            precondition(popup.screen?.visibleFrame.contains(popup.frame) == true)
            let start = ProcessInfo.processInfo.systemUptime
            clickMenu()
            DispatchQueue.main.async {
                guard let settings = app.windows.first(where: { $0.title == "Headroom 설정" && $0.isVisible }) else { return }
                settings.displayIfNeeded()
                CATransaction.flush()
                settingsTimes.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            }
            return popup
        }
        autoreleasepool { RunLoop.main.run(until: Date().addingTimeInterval(0.3)) }
        precondition(!controller.isMenuVisible, "Clicking Settings should dismiss the menu")
        precondition(menuView != nil && popup.contentView == nil, "Detach the menu host after closing")
        let settings = app.windows.filter { $0.title == "Headroom 설정" }
        precondition(settings.count == 1 && settings[0].isVisible)
        let window = settings[0]
        precondition(orderRelativeToCover(window) == [window.windowNumber, coverID],
                     "Settings must open in front of the other application")
        precondition(window.contentLayoutRect.width >= 468 && window.contentLayoutRect.height >= 450)
        precondition(window.contentView is SettingsPanel)
        window.close()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        precondition(!window.isVisible)
        return (popup, window)
    }
    let (popup, window) = exerciseSettings()
    let settings = window.contentView!
    for _ in 1..<10 {
        let (nextPopup, nextWindow) = exerciseSettings()
        precondition(nextPopup === popup && nextWindow === window && nextWindow.contentView === settings)
    }
    coverProcess.terminate()
    let reopens = settingsTimes.dropFirst().sorted()
    precondition(reopens.count == 9, "Each Settings click must present a visible window")
    print(String(format: "Settings click to display, median of 9 reopens: %.2f ms", reopens[reopens.count / 2]))
    // Rapid toggles can span multiple run loop turns, or happen in the same turn.
    controller.toggleMenu(button)
    controller.closeMenu()
    RunLoop.main.run(until: Date().addingTimeInterval(0.06))
    precondition(!controller.isMenuVisible && popup.contentView === menuView, "Keep the host for a quick reopen")
    if !live { for agent in Agent.allCases { model.setVisible(false, for: agent) } }
    controller.toggleMenu(button)
    controller.closeMenu()
    controller.toggleMenu(button)
    precondition(popup.contentView === menuView)
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    precondition(controller.isMenuVisible && popup.contentView === menuView)
    if !live {
        precondition(popup.frame.height < 300, "Refresh content changed during a quick close")
        for agent in Agent.allCases { model.setVisible(true, for: agent) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
    }
    clickMenu(close: true)
    RunLoop.main.run(until: Date().addingTimeInterval(0.15))
    precondition(!controller.isMenuVisible, "Dismiss button")
    for key: UInt16 in [53, 13] {
        reopen()
        let char = key == 53 ? "\u{1b}" : "w"
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: key == 53 ? [] : .command,
                                     timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: popup.windowNumber,
                                     context: nil, characters: char, charactersIgnoringModifiers: char,
                                     isARepeat: false, keyCode: key)!
        precondition(popup.performKeyEquivalent(with: event) && !controller.isMenuVisible)
    }
    reopen()
    button.performClick(nil)
    precondition(!controller.isMenuVisible, "Second status click")
    if !live {
        // Call the same handler as AppKit without sending clicks to another app.
        for type in [NSEvent.EventType.leftMouseDown, .rightMouseDown, .otherMouseDown] {
            func outsideClick() -> NSEvent {
                NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: [],
                                   timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                                   context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            }
            let queued = outsideClick()
            controller.handleOutsideClick(queued)
            reopen()
            controller.handleOutsideClick(queued)
            precondition(controller.isMenuVisible, "A queued click must not dismiss a reopened menu")
            controller.handleOutsideClick(outsideClick())
            precondition(!controller.isMenuVisible, "A new outside click must dismiss the menu")
        }

        reopen()
        let shortcut = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: popup.windowNumber,
                                        context: nil, characters: ",", charactersIgnoringModifiers: ",",
                                        isARepeat: false, keyCode: 43)!
        precondition(popup.performKeyEquivalent(with: shortcut))
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        precondition(!controller.isMenuVisible && window.isVisible && window.contentView === settings)
        window.close()
        reopen()
        SettingsWindow.show(model)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: 10, y: 10), modifierFlags: [],
                                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                           context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            NSApp.sendEvent(event)
        }
        precondition(!controller.isMenuVisible, "Clicking the settings window should dismiss the menu")
        window.close()
        reopen()
        let top = popup.frame.maxY
        for agent in Agent.allCases { model.setVisible(false, for: agent) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let folded = popup.frame
        precondition(folded.maxY == top && folded.height < 300)
        for agent in Agent.allCases { model.setVisible(true, for: agent) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        precondition(popup.frame.maxY == top && popup.frame.height > folded.height)
        precondition(popup.screen?.visibleFrame.contains(popup.frame) == true)
        controller.closeMenu()

        // Move the anchor and change the model while the same menu host is detached.
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        precondition(popup.contentView == nil)
        let screen = host.screen!.visibleFrame
        host.setFrameOrigin(NSPoint(x: screen.midX, y: screen.minY + 320))
        for agent in Agent.allCases { model.setVisible(false, for: agent) }
        reopen()
        let anchor = host.convertToScreen(button.convert(button.bounds, to: nil))
        let placement = MenuPlacement(visible: screen, anchor: anchor)
        precondition(popup.frame.height == folded.height && popup.contentView === menuView)
        for agent in Agent.allCases { model.setVisible(true, for: agent) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        precondition(popup.frame == placement.frame(for: NSSize(width: 374, height: 720)))

        // Keep more content than fits even at the normal maximum menu height.
        let readings = model.readings
        let limits = (1...6).map { Limit("한도 \($0)", remaining: 62, reset: nil) }
        for agent in Agent.allCases { model.readings[agent] = Reading(limits) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        for viaSettings in [false, true] {
            let scroll = controls(NSScrollView.self, in: menuView!).first!
            precondition(scroll.documentView!.frame.height > 720)
            scroll.documentView!.scroll(NSPoint(x: 0, y: 94))
            precondition(scroll.contentView.bounds.minY > 0)
            if viaSettings {
                clickMenu()
                precondition(window.isVisible && !controller.isMenuVisible)
                window.close()
            } else {
                controller.closeMenu()
            }
            controller.toggleMenu(button)
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            precondition(controller.isMenuVisible && popup.contentView === menuView)
            precondition(scroll.contentView.bounds.minY == 0, "Show the first card on a quick reopen")
        }
        controller.closeMenu()
        model.readings = readings

        func controls<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
            view.subviews.flatMap { child in
                if let control = child as? T { return [control] }
                return controls(type, in: child)
            }
        }
        let segments = controls(NSSegmentedControl.self, in: settings)
        let mode = segments.first { $0.label(forSegment: 0) == "사용량" }!
        let priority = segments.first { $0.label(forSegment: 0) == "5시간" }!
        let switches = controls(NSSwitch.self, in: settings)
        let menus = controls(NSPopUpButton.self, in: settings)
        let target = menus.first { $0.itemTitles.first == "전체" }!
        let days = menus.first { $0.itemTitles == Dashboard.retentionOptions.map { "\($0)일" } }!
        precondition(switches.count == Agent.allCases.count && mode.selectedSegment == 1)
        precondition(priority.selectedSegment == 0)
        model.displayMode = .used
        model.preferredPeriod = .week
        model.setVisible(false, for: .gemini)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        precondition(mode.selectedSegment == 1, "Closed settings must stop observing the dashboard")
        SettingsWindow.show(model)
        precondition(window.contentView === settings && mode.selectedSegment == 0)
        precondition(priority.selectedSegment == 1)
        priority.selectedSegment = 0
        precondition(priority.sendAction(priority.action, to: priority.target) && model.preferredPeriod == .fiveHours)
        priority.selectedSegment = 1
        precondition(priority.sendAction(priority.action, to: priority.target) && model.preferredPeriod == .week)
        model.preferredPeriod = .fiveHours
        let toggle = switches.first { $0.tag == Agent.allCases.firstIndex(of: .gemini) }!
        precondition(toggle.state == .off && !target.itemTitles.contains(Agent.gemini.rawValue))
        target.selectItem(withTitle: Agent.claude.rawValue)
        precondition(target.sendAction(target.action, to: target.target) && model.selected == .claude)
        days.selectItem(withTitle: "7일")
        precondition(days.sendAction(days.action, to: days.target) && model.backupDays == 7)
        toggle.state = .on
        precondition(toggle.sendAction(toggle.action, to: toggle.target))
        precondition(!model.hidden.contains(.gemini))
        model.displayMode = .remaining
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        precondition(mode.selectedSegment == 1, "Open settings must reflect dashboard changes")
        precondition(priority.selectedSegment == 0)
        precondition(target.itemTitles.contains(Agent.gemini.rawValue) && target.title == Agent.claude.rawValue)
        mode.selectedSegment = 0
        precondition(mode.sendAction(mode.action, to: mode.target))
        precondition(model.displayMode == .used)
        model.displayMode = .remaining
        window.close()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        precondition(mode.selectedSegment == 0, "Closing must also stop queued updates")

        weak var released: Dashboard?
        weak var releasedController: MenuController?
        autoreleasepool {
            let temporary = Dashboard(start: false, defaults: testDefaults)
            released = temporary
            let transient = MenuController(model: temporary)
            releasedController = transient
            transient.toggleMenu(button)
            transient.closeMenu()
            SettingsWindow.show(temporary)
            app.windows.first { $0.title == "Headroom 설정" && $0.isVisible }!.close()
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        precondition(releasedController == nil, "The global click monitor must not retain the menu controller")
        precondition(released == nil, "Cached windows must not retain the dashboard")
    }
    for screen in [NSRect(x: -1280, y: 100, width: 1280, height: 496),
                   NSRect(x: 1900, y: -800, width: 1920, height: 960)] {
        for x in [screen.minX, screen.midX, screen.maxX - 10] {
            let layout = MenuPlacement(visible: screen, anchor: NSRect(x: x, y: screen.maxY, width: 10, height: 24))
            let large = layout.frame(for: NSSize(width: 374, height: 1900))
            let small = layout.frame(for: NSSize(width: 374, height: 210))
            precondition(screen.contains(large) && screen.contains(small) && large.maxY == small.maxY)
        }
    }
    print("Close button, Escape, Command-W, toggle and display bounds passed")
    host.close()
    print("10 Settings clicks, menu host reuse, settings reuse and observation lifecycle passed")
}

if !live {
    // OpenCodex can drop the expired 5h window while still serving the cached week.
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let cli = dir.appendingPathComponent("ocx")
    let fresh = cli.appendingPathExtension("fresh")
    let script = #"""
    #!/bin/sh
    case "$*" in
      "account list anthropic --quota --json") quota='"weeklyPercent":63' ;;
      "account list anthropic --quota --refresh --json") read -r quota < "$0.fresh" || exit 1 ;;
      *) exit 1 ;;
    esac
    printf '{"accounts":[{"id":"c","provider":"anthropic","type":"oauth","quota":{%s}}]}\n' "$quota"
    """#
    try Data(script.utf8).write(to: cli)
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
    try Data("\"weeklyPercent\":63,\"fiveHourPercent\":12\n".utf8).write(to: fresh)
    UserDefaults.standard.register(defaults: ["openCodexLocation": cli.path])
    let dashboard = Dashboard(start: false, defaults: testDefaults)
    dashboard.locateOpenCodex()
    precondition(dashboard.command == cli)
    dashboard.setVisible(false, for: .codex)
    dashboard.setVisible(false, for: .gemini)
    dashboard.selected = .claude
    dashboard.displayMode = .used
    @MainActor func waitForClaude(_ dashboard: Dashboard) -> MenuValue {
        let deadline = Date().addingTimeInterval(5)
        while !dashboard.loading.isEmpty && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        precondition(dashboard.loading.isEmpty && dashboard.errors.isEmpty)
        return dashboard.menuValues[0]
    }
    dashboard.preferredPeriod = .week
    dashboard.refresh()
    precondition(waitForClaude(dashboard).weekly && dashboard.limits(.claude).count == 1)
    dashboard.preferredPeriod = .fiveHours
    let recovered = waitForClaude(dashboard)
    precondition(!recovered.weekly && recovered.text == "12%", "Recover Claude's 5h quota from a weekly-only cache")
    precondition(dashboard.limits(.claude).count == 2)

    try Data("\"weeklyPercent\":65\n".utf8).write(to: fresh)
    let fallback = Dashboard(start: false, defaults: testDefaults)
    fallback.refresh()
    let weekly = waitForClaude(fallback)
    precondition(weekly.weekly && weekly.text == "65%")
    // Opening the menu rechecks the single account without bypassing the cache twice.
    fallback.readings[.claude] = Reading(fallback.limits(.claude), date: date.addingTimeInterval(-10))
    fallback.update(menuOpened: true)
    precondition(waitForClaude(fallback).text == "63%")

    // Cross the reset between polls. A CLI without --refresh still provides a usable week.
    try Data().write(to: fresh)
    let rollover = Dashboard(start: false, defaults: testDefaults)
    rollover.preferredPeriod = .week
    rollover.refresh()
    precondition(waitForClaude(rollover).weekly)
    rollover.now = date.addingTimeInterval(-10)
    rollover.readings[.claude] = Reading([Limit("5시간", remaining: 20, reset: date.addingTimeInterval(-5)),
                                         Limit("주간", remaining: 50, reset: nil)], date: rollover.now)
    rollover.preferredPeriod = .fiveHours
    precondition(rollover.menuValues[0].text == "80%" && rollover.loading.isEmpty)
    rollover.update()
    let afterReset = waitForClaude(rollover)
    precondition(afterReset.weekly && afterReset.text == "63%")
    print("Claude 5h recovery, weekly fallback, retry interval and reset passed")
}

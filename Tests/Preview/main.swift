import AppKit
import SwiftUI
import Usage

let app = NSApplication.shared
var model = Dashboard(start: false)
model.locateOpenCodex()
let date = Date()
let reset = Int(date.timeIntervalSince1970)
let codex = Quota.accounts(Data(#"""
{"accounts":[
    {"id":"a","provider":"openai","type":"codex","label":"Personal","quota":{"fiveHourPercent":45,"weeklyPercent":28}},
    {"id":"b","provider":"openai","type":"codex","label":"Studio","active":true,"quota":{"fiveHourPercent":22,"weeklyPercent":54,"fiveHourResetAt":\#(reset+8640),"weeklyResetAt":\#(reset+327000)}}
]}
"""#.utf8), agent: .codex)
model.setAccounts(codex, for: .codex)
precondition(model.primary(.codex)?.display == "78%")
model.pick("a", for: .codex)
precondition(model.primary(.codex)?.display == "55%")
model.setAccounts(codex.reversed(), for: .codex)
precondition(model.account(.codex)?.id == "a")
model.pick(nil, for: .codex)
model.setAccounts(codex, for: .codex)
model.setAccounts(Quota.accounts(Data(#"""
{"accounts":[{"id":"c","provider":"anthropic","type":"oauth","active":true,"quota":{"fiveHourPercent":91,"weeklyPercent":29,"fiveHourResetAt":\#(reset+1500),"weeklyResetAt":\#(reset+162000)}}]}
"""#.utf8), agent: .claude), for: .claude)
model.setAccounts(Quota.accounts(Data(#"""
{"accounts":[{"id":"d","provider":"google-antigravity","type":"oauth","active":true,"quota":{"customWindows":[{"label":"Gem","percent":8,"resetAt":\#(reset+5100)},{"label":"Gem (Weekly)","percent":33,"resetAt":\#(reset+270000)}]}}]}
"""#.utf8), agent: .gemini), for: .gemini)
precondition(model.menuValues.map { $0.1 } == ["78%", "9%", "92%"])
for agent in Agent.allCases {
    precondition(agent.artwork(dark: false).isValid && agent.artwork(dark: true).isValid)
}
let live = CommandLine.arguments.contains("--live")
if live {
    model = Dashboard(start: false)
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
        Panel(model: model)
    }.frame(width: 374).environment(\.colorScheme, scheme)
    let name = (live ? "live-" : "") + "\(scheme)"
    try capture(panel, file: name)
    try capture(SettingsPanel(model: model).environment(\.colorScheme, scheme), file: "settings-" + name)
}

if CommandLine.arguments.contains("--window-test") {
    SettingsWindow.show(model)
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    let settings = app.windows.filter { $0.title == "Headroom 설정" }
    precondition(settings.count == 1 && settings[0].isVisible)
    let window = settings[0]
    print("Settings content:", window.contentLayoutRect.size)
    precondition(window.contentLayoutRect.width >= 468 && window.contentLayoutRect.height >= 450)
    window.close()
    SettingsWindow.show(model)
    precondition(window.isVisible && app.windows.filter { $0.title == "Headroom 설정" }.count == 1)
    window.close()
    print("Settings window open, close and reuse passed")
}

import Combine
import ServiceManagement
import SwiftUI
import Usage

protocol LoginItem {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItem {}

struct HeadroomIcon: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: Mark.menu).renderingMode(.original).resizable().scaledToFit()
            .frame(width: size, height: size)
    }
}

@MainActor
final class SettingsWindow: NSWindow {
    private static var current: SettingsWindow?
    private let panel: SettingsPanel

    private init(model: Dashboard) {
        panel = SettingsPanel(model: model)
        super.init(contentRect: panel.frame, styleMask: [.titled, .closable, .miniaturizable],
                   backing: .buffered, defer: true)
        contentView = panel
        title = "Headroom 설정"
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        animationBehavior = .none
        center()
    }

    static func show(_ model: Dashboard) {
        if current?.panel.model !== model {
            current?.close()
            current = SettingsWindow(model: model)
        }
        guard let window = current else { return }
        window.panel.connect()
        if window.isMiniaturized { window.deminiaturize(nil) }
        // A nonactivating menu can leave another app's floating panel in front.
        NSApp.activate()
        window.level = .floating
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    override func becomeKey() {
        super.becomeKey()
        panel.refreshLoginItem()
    }

    override func resignKey() {
        super.resignKey()
        level = .normal
    }

    override func close() {
        panel.disconnect()
        super.close()
    }
}

// All sections share the same top-down coordinate system, including the scrolling form.
private final class Section: NSView {
    override var isFlipped: Bool { true }
    var rounded = false
    var separators: [CGFloat] = []

    func add(_ view: NSView, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
        view.frame = NSRect(x: x, y: y, width: width, height: height)
        addSubview(view)
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        if rounded {
            NSColor.labelColor.withAlphaComponent(dark ? 0.045 : 0.03).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 13, yRadius: 13).fill()
        }
        NSColor.separatorColor.setFill()
        for y in separators { NSRect(x: 14, y: y, width: bounds.width - 28, height: 1).fill() }
        NSColor.labelColor.withAlphaComponent(dark ? 0.08 : 0.055).setFill()
        // Paint the button backgrounds together to avoid a separate bezel for every control.
        for case let button as NSButton in subviews {
            guard !button.isHidden, button.bezelStyle == .rounded, !button.isBordered else { continue }
            NSBezierPath(roundedRect: button.frame, xRadius: 6, yRadius: 6).fill()
        }
    }
}

// Observe the dashboard only while settings are visible.
@MainActor
final class SettingsPanel: NSScrollView {
    private struct AgentRow {
        let agent: Agent
        let view: Section
        let icon: NSImageView
        let status: NSTextField
        let source: NSPopUpButton
        let toggle: NSSwitch
    }

    private static let width: CGFloat = 468
    private let sourceOptions: [Source] = [.automatic, .openCodex, .direct]
    private let form = Section()
    private let location = Section()
    private let list = Section()
    private let backup = Section()
    private let limits = Section()
    private let updater = Section()
    private var rows = [AgentRow]()
    private var currentLayout: Layout?
    private(set) weak var model: Dashboard?
    private let changes: Publishers.Merge<ObservableObjectPublisher, ObservableObjectPublisher>
    private let updates = Updates.shared
    private var subscription: AnyCancellable?
    private var pending = false
    private var maximumHeight: CGFloat = 720

    private let loginItem: any LoginItem
    private lazy var login = NSButton(checkboxWithTitle: "로그인 시 자동으로 열기", target: self, action: #selector(toggleLogin))
    private lazy var approval = button("시스템 설정에서 허용…", #selector(openLoginItems))
    private let checkLabel = NSTextField(labelWithString: "")
    private let checkIcon = NSImageView()
    private let path = NSTextField(wrappingLabelWithString: "")
    private lazy var choose = button("위치 선택…", #selector(selectLocation))
    private lazy var detect = button("자동으로 찾기", #selector(findLocation))
    private lazy var refresh = button("다시 확인", #selector(checkLocation))
    private lazy var claude = button("", #selector(toggleClaude))
    private lazy var gemini = button("", #selector(toggleGemini))
    private lazy var days = popup("보관 기간", Dashboard.retentionOptions.map { "\($0)일" }, #selector(selectDays))
    private let notice = NSTextField(labelWithString: "")
    private lazy var display = NSSegmentedControl(labels: ["사용량", "남은 사용량"], trackingMode: .selectOne,
                                                  target: self, action: #selector(selectMode))
    private lazy var priority = NSSegmentedControl(labels: ["5시간", "주간"], trackingMode: .selectOne,
                                                   target: self, action: #selector(selectPeriod))
    private lazy var target = popup("표시 대상", [], #selector(selectAgent))
    private var agents: [Agent?] = []
    private let lastCheck = NSTextField(labelWithString: "")
    private lazy var check = button("지금 확인…", #selector(checkUpdates))
    private lazy var automatic = NSButton(checkboxWithTitle: "자동으로 확인", target: self, action: #selector(toggleChecks))
    private lazy var install = NSButton(checkboxWithTitle: "자동 다운로드 및 설치", target: self, action: #selector(toggleInstall))

    init(model: Dashboard, maxHeight: CGFloat? = nil, loginItem: any LoginItem = SMAppService.mainApp) {
        self.model = model
        self.loginItem = loginItem
        changes = model.objectWillChange.merge(with: Updates.shared.objectWillChange)
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 660))
        drawsBackground = true
        backgroundColor = .windowBackgroundColor
        scrollerStyle = .overlay
        autohidesScrollers = true
        build()
        documentView = form
        connect(maxHeight: maxHeight)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func text(_ title: String, _ font: NSFont = .systemFont(ofSize: 13), secondary: Bool = false) -> NSTextField {
        let field = NSTextField(labelWithString: title)
        field.font = font
        if secondary { field.textColor = .secondaryLabelColor }
        return field
    }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.isBordered = false
        button.bezelStyle = .rounded
        return button
    }

    private func popup(_ title: String, _ items: [String], _ action: Selector) -> NSPopUpButton {
        let control = NSPopUpButton(frame: .zero, pullsDown: false)
        control.addItems(withTitles: items)
        control.isBordered = false
        control.bezelStyle = .rounded
        control.target = self
        control.action = action
        control.setAccessibilityLabel(title)
        return control
    }

    private func image(_ icon: NSImage) -> NSImageView {
        let view = NSImageView(image: icon)
        view.imageScaling = .scaleProportionallyUpOrDown
        return view
    }

    private func build() {
        let title = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let small = NSFont.systemFont(ofSize: 11)
        let body = NSFont.systemFont(ofSize: 12)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.4.0"
        let name = NSFont.systemFont(ofSize: 21, weight: .bold)
        let logo = text("Headroom", name.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 21) } ?? name)
        form.add(image(Mark.menu), 20, 20, 52, 52)
        form.add(logo, 80, 25, ceil(logo.intrinsicContentSize.width), 26)
        form.add(text("v" + version, body, secondary: true), logo.frame.maxX + 6, 32, 82, 16)
        form.add(text("Know how much AI you have left.", body, secondary: true), 80, 53, 202, 16)
        let loginWidth = ceil(login.intrinsicContentSize.width)
        form.add(login, Self.width - 20 - loginWidth, 36, loginWidth, 21)
        approval.bezelStyle = .inline
        approval.font = small
        approval.contentTintColor = .linkColor
        form.add(approval, login.frame.minX, 50, loginWidth, 19)
        for pane in [location, list, limits, updater] { pane.rounded = true }

        for field in [notice, lastCheck] {
            field.font = small
            field.textColor = .secondaryLabelColor
        }
        form.add(location, 20, 85, 428, 103)
        location.add(text("OpenCodex", title), 12, 14, 115, 17)
        location.add(checkIcon, 0, 15, 15, 15)
        location.add(checkLabel, 0, 14, 120, 17)
        path.isSelectable = true
        path.textColor = .secondaryLabelColor
        path.maximumNumberOfLines = 2
        path.lineBreakMode = .byCharWrapping
        path.cell?.truncatesLastVisibleLine = true
        location.add(path, 12, 35, 404, 29)
        refresh.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        refresh.imagePosition = .imageLeading
        refresh.imageHugsTitle = true
        location.add(choose, 14, 64, 84, 25)
        location.add(detect, 106, 64, 111, 25)
        location.add(refresh, 319, 64, 95, 25)

        form.add(text("에이전트 표시 및 사용량 출처", title), 18, 201, 420, 17)
        form.add(list, 20, 224, 428, 162)
        buildRows(font: small)

        form.add(backup, 20, 0, 428, 64)
        backup.add(text("표시를 끄면 메뉴 막대와 팝업에서 숨기고 자동 조회를 멈춥니다.", small, secondary: true), -2, 7, 432, 15)
        backup.add(text("Claude Code 설정 백업 보관 기간"), -2, 31, 224, 18)
        backup.add(days, 258, 27, 76, 25)
        backup.add(button("백업 삭제…", #selector(deleteBackups)), 345, 27, 83, 25)
        backup.add(notice, -2, 57, 432, 15)

        form.add(limits, 20, 0, 428, 156)
        display.setAccessibilityLabel("한도 표시")
        limits.add(text("한도 표시", title), 12, 17, 200, 18)
        limits.add(display, 252, 14, 162, 25)
        limits.separators = [48, 108]
        priority.setAccessibilityLabel("한도 우선순위")
        limits.add(text("한도 우선순위", title), 12, 59, 210, 17)
        limits.add(text("메뉴 막대와 팝업에 먼저 표시합니다.", body, secondary: true), 12, 79, 230, 16)
        limits.add(priority, 252, 65, 162, 25)
        limits.add(text("메뉴 막대 표시 대상", title), 12, 123, 210, 18)
        limits.add(target, 252, 120, 162, 25)

        form.add(updater, 20, 0, 428, 78)
        updater.add(text("앱 업데이트", title), 12, 17, 83, 18)
        if let problem = updates.problem {
            let issue = text(problem, small, secondary: true)
            issue.maximumNumberOfLines = 2
            issue.lineBreakMode = .byWordWrapping
            updater.add(issue, 12, 40, 404, 33)
        } else {
            updater.add(lastCheck, 98, 18, 218, 15)
            updater.add(check, 331, 14, 83, 25)
            updater.add(automatic, 14, 45, 110, 21)
            updater.add(install, 140, 45, 200, 21)
        }
    }

    private func buildRows(font small: NSFont) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        for (i, agent) in Agent.allCases.enumerated() {
            let row = Section()
            list.add(row, 0, 0, 428, 51)
            let icon = image(agent.artwork(dark: dark))
            let size: CGFloat = agent == .claude ? 26 : 32
            row.add(icon, 30 - size / 2, 25 - size / 2, size, size)
            if agent == .claude {
                icon.wantsLayer = true
                icon.layer?.cornerRadius = 6
                icon.layer?.masksToBounds = true
            }
            row.add(text(agent.rawValue, .systemFont(ofSize: 13, weight: .medium)), 53, 9, 170, 17)
            let status = NSTextField(wrappingLabelWithString: "")
            status.font = small
            status.textColor = .secondaryLabelColor
            status.maximumNumberOfLines = 2
            row.add(status, 53, 28, 170, 15)
            if agent != .codex {
                let action = agent == .claude ? claude : gemini
                action.bezelStyle = .inline
                action.font = small
                action.alignment = .left
                action.contentTintColor = .linkColor
                row.add(action, 54, 43, 165, 18)
            }
            let menu = popup(agent.rawValue, ["자동", "OpenCodex만", agent == .claude ? "상태 표시줄" : "기본 CLI"],
                             #selector(changeSource))
            menu.tag = i
            row.add(menu, 230, 13, 132, 25)
            let toggle = NSSwitch()
            toggle.tag = i
            toggle.controlSize = .small
            toggle.target = self
            toggle.action = #selector(toggleVisibility)
            toggle.toolTip = agent.rawValue + " 사용량 표시"
            toggle.setAccessibilityLabel(agent.rawValue + " 표시")
            row.add(toggle, 370, 15, 44, 20)
            rows.append(AgentRow(agent: agent, view: row, icon: icon, status: status, source: menu, toggle: toggle))
        }
    }

    func connect(maxHeight: CGFloat? = nil) {
        guard let model, subscription == nil else { return }
        let screen = window?.screen ?? NSScreen.main
        maximumHeight = maxHeight ?? (screen?.visibleFrame.height ?? 760) - 48
        subscription = changes.sink { [weak self] in
            guard let self, !self.pending else { return }
            self.pending = true
            DispatchQueue.main.async { [weak self] in
                self?.pending = false
                if let self, self.subscription != nil, let model = self.model { self.update(model) }
            }
        }
        refreshLoginItem()
        update(model)
        if contentView.bounds.minY != 0 { form.scroll(.zero) }
    }

    func disconnect() {
        subscription = nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        for row in rows { row.icon.image = row.agent.artwork(dark: dark) }
    }

    private func update(_ model: Dashboard) {
        updateLocation(model)
        updateRows(model)
        if let period = Dashboard.retentionOptions.firstIndex(of: model.backupDays), days.indexOfSelectedItem != period {
            days.selectItem(at: period)
        }
        let messageText = model.backupNotice ?? ""
        if notice.stringValue != messageText { notice.stringValue = messageText }
        let mode = model.displayMode == .used ? 0 : 1
        if display.selectedSegment != mode { display.selectedSegment = mode }
        let preferred = model.preferredPeriod == .fiveHours ? 0 : 1
        if priority.selectedSegment != preferred { priority.selectedSegment = preferred }
        let visible: [Agent?] = [nil] + model.visibleAgents
        if agents != visible {
            agents = visible
            target.removeAllItems()
            target.addItems(withTitles: agents.map { $0?.rawValue ?? "전체" })
        }
        let selected = agents.firstIndex(of: model.selected) ?? 0
        if target.indexOfSelectedItem != selected { target.selectItem(at: selected) }
        if updates.problem == nil {
            let time = updates.lastCheck.map { "최근 확인 " + $0.formatted(date: .abbreviated, time: .shortened) } ?? ""
            if lastCheck.stringValue != time { lastCheck.stringValue = time }
            let canCheck = updates.canCheck || updates.availableVersion != nil
            if check.isEnabled != canCheck { check.isEnabled = canCheck }
            let checks: NSControl.StateValue = updates.automaticChecks ? .on : .off
            if automatic.state != checks { automatic.state = checks }
            let downloads: NSControl.StateValue = updates.automaticChecks && updates.automaticInstall ? .on : .off
            if install.state != downloads { install.state = downloads }
            if install.isEnabled != updates.automaticChecks { install.isEnabled = updates.automaticChecks }
        }
        resize(for: Layout(claude: !model.hidden.contains(.claude) && (model.linked || model.source(.claude) == .direct),
                           gemini: !model.hidden.contains(.gemini) && (model.enabled || model.source(.gemini) == .direct),
                           notice: model.backupNotice != nil, height: maximumHeight))
    }

    private func updateLocation(_ model: Dashboard) {
        let canRefresh = model.loading.isEmpty
        let found = model.command != nil
        let hint = found ? "실행 파일 확인됨" : "위치 확인 필요"
        if checkLabel.stringValue != hint {
            checkLabel.stringValue = hint
            checkLabel.textColor = found ? .systemTeal : .systemOrange
            checkLabel.sizeToFit()
            checkLabel.frame.origin.x = 416 - checkLabel.frame.width
            checkIcon.frame.origin.x = checkLabel.frame.minX - 18
            checkIcon.contentTintColor = checkLabel.textColor
            checkIcon.image = NSImage(systemSymbolName: found ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                                      accessibilityDescription: nil)
        }
        let url = model.command ?? model.customLocation
        let message = url?.path ?? "OpenCodex.app을 선택하면 앱에 내장된 ocx를 사용합니다."
        if path.stringValue != message {
            path.font = url == nil ? .systemFont(ofSize: 12) : .monospacedSystemFont(ofSize: 11, weight: .regular)
            path.stringValue = message
            path.toolTip = url?.path
            let textHeight = path.sizeThatFits(NSSize(width: path.frame.width, height: 30)).height
            path.frame.origin.y = textHeight > 18 ? 34 : 39
        }
        if detect.isHidden != (model.customLocation == nil) {
            detect.isHidden = model.customLocation == nil
            location.needsDisplay = true
        }
        if refresh.isEnabled != canRefresh {
            for action in [choose, detect, refresh] { action.isEnabled = canRefresh }
            refresh.title = canRefresh ? "다시 확인" : "조회 중…"
        }
    }

    private func updateRows(_ model: Dashboard) {
        for row in rows {
            let agent = row.agent
            let hidden = model.hidden.contains(agent)
            let value = status(agent, model)
            if row.status.stringValue != value {
                row.status.stringValue = value
                row.status.toolTip = value
                let width = row.status.frame.width
                let textHeight = row.status.sizeThatFits(NSSize(width: width, height: 30)).height
                let height: CGFloat = textHeight > 15 ? 30 : 15
                if height != row.status.frame.height {
                    row.status.frame.size.height = height
                    currentLayout = nil
                }
            }
            if let index = sourceOptions.firstIndex(of: model.source(agent)), row.source.indexOfSelectedItem != index {
                row.source.selectItem(at: index)
            }
            let enabled = !hidden && !model.loading.contains(agent)
            if row.source.isEnabled != enabled { row.source.isEnabled = enabled }
            let state: NSControl.StateValue = hidden ? .off : .on
            if row.toggle.state != state { row.toggle.state = state }
        }
        let claudeAction = model.linked ? "상태 표시줄 연결 해제…" : "상태 표시줄 연결…"
        if claude.title != claudeAction { claude.title = claudeAction }
        let geminiAction = model.enabled ? "agy 조회 중지" : "agy 조회 시작"
        if gemini.title != geminiAction { gemini.title = geminiAction }
    }

    private struct Layout: Equatable {
        let claude: Bool
        let gemini: Bool
        let notice: Bool
        let height: CGFloat
    }

    private func resize(for layout: Layout) {
        guard currentLayout != layout else { return }
        currentLayout = layout
        claude.isHidden = !layout.claude
        gemini.isHidden = !layout.gemini
        notice.isHidden = !layout.notice
        var y: CGFloat = 4
        var lines = [CGFloat]()
        for (i, row) in rows.enumerated() {
            let agent = row.agent
            if i > 0 { lines.append(y) }
            let showsAction = (agent == .claude && !claude.isHidden) || (agent == .gemini && !gemini.isHidden)
            let height: CGFloat = row.status.frame.maxY + (showsAction ? 25 : 8)
            if showsAction {
                let action = agent == .claude ? claude : gemini
                action.frame.origin.y = row.status.frame.maxY
            }
            let shift = floor(height / 2)
            row.view.frame = NSRect(x: 0, y: y, width: 428, height: height)
            row.source.frame.origin.y = shift - 12
            row.toggle.frame.origin.y = shift - 10
            row.icon.frame.origin.y = shift - row.icon.frame.height / 2
            y += height
        }
        list.separators = lines
        list.needsDisplay = true
        list.frame.size.height = y + 5
        backup.frame.origin.y = list.frame.maxY
        backup.frame.size.height = notice.isHidden ? 64 : 85
        limits.frame.origin.y = backup.frame.maxY
        updater.frame.origin.y = limits.frame.maxY + 13
        let height = updater.frame.maxY + 20
        form.setFrameSize(NSSize(width: Self.width, height: height))
        hasVerticalScroller = height > layout.height
        let size = NSSize(width: Self.width, height: min(height, layout.height))
        guard frame.size != size else { return }
        if let window { window.setContentSize(size) }
        else { setFrameSize(size) }
    }

    @objc private func findLocation() { model?.setLocation(nil) }
    @objc private func checkLocation() { model?.refresh() }
    @objc private func selectDays() {
        let index = days.indexOfSelectedItem
        if Dashboard.retentionOptions.indices.contains(index) { model?.backupDays = Dashboard.retentionOptions[index] }
    }
    @objc private func selectMode() { model?.displayMode = display.selectedSegment == 0 ? .used : .remaining }
    @objc private func selectPeriod() { model?.preferredPeriod = priority.selectedSegment == 0 ? .fiveHours : .week }
    @objc private func selectAgent() {
        let index = target.indexOfSelectedItem
        if agents.indices.contains(index) { model?.selected = agents[index] }
    }
    @objc private func changeSource(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        if sourceOptions.indices.contains(index) { model?.changeSource(rows[sender.tag].agent, to: sourceOptions[index]) }
    }
    @objc private func toggleVisibility(_ sender: NSSwitch) {
        model?.setVisible(sender.state == .on, for: rows[sender.tag].agent)
    }
    @objc private func checkUpdates() { updates.check() }
    @objc private func toggleChecks() { updates.setAutomaticChecks(automatic.state == .on) }
    @objc private func toggleInstall() { updates.setAutomaticInstall(install.state == .on) }

    func refreshLoginItem() {
        let status = loginItem.status
        let needsApproval = status == .requiresApproval
        login.state = status == .enabled ? .on : .off
        login.isEnabled = !needsApproval
        login.frame.origin.y = needsApproval ? 25 : 36
        approval.isHidden = !needsApproval
    }

    @objc private func toggleLogin() {
        do {
            if login.state == .on { try loginItem.register() }
            else { try loginItem.unregister() }
        } catch {
            refreshLoginItem()
            if approval.isHidden {
                _ = alert("로그인 항목을 변경할 수 없습니다.", message: error.localizedDescription)
            }
            return
        }
        refreshLoginItem()
    }

    @objc private func openLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }

    @objc private func toggleGemini() {
        guard let model else { return }
        model.enabled.toggle()
        if model.enabled { model.query(.gemini) }
        else if model.pools[.gemini] == nil {
            model.readings[.gemini] = nil
            model.errors[.gemini] = nil
        }
    }

    private func alert(_ title: String, message: String, confirm: String? = nil, destructive: Bool = false) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        if let confirm {
            alert.addButton(withTitle: "취소").keyEquivalent = "\u{1b}"
            let action = alert.addButton(withTitle: confirm)
            action.hasDestructiveAction = destructive
        } else { alert.addButton(withTitle: "확인") }
        return alert.runModal() == .alertSecondButtonReturn
    }

    @objc private func deleteBackups() {
        if alert("Claude Code 설정 백업을 모두 삭제할까요?",
                 message: "Headroom이 저장한 설정 백업은 복구할 수 없습니다. 현재 설정과 사용량 기록은 유지합니다.",
                 confirm: "모두 삭제", destructive: true) {
            model?.cleanBackups(all: true)
        }
    }

    @objc private func toggleClaude() {
        guard let model else { return }
        let action = model.linked
            ? "기존 상태 표시줄 명령을 복원하고 사용량 기록을 삭제합니다."
            : "기존 상태 표시줄 명령 앞에 Headroom을 추가합니다. 사용량 기록에는 한도와 시각만 저장합니다. 연결 후 Claude Code를 다시 시작하세요."
        guard alert(model.linked ? "Claude Code 연결을 해제할까요?" : "Claude Code 상태 표시줄을 연결할까요?",
                    message: "변경 전에 ~/.claude/settings.json 전체를 백업합니다. 백업 보관 기간은 \(model.backupDays)일입니다.\n\n\(action)",
                    confirm: model.linked ? "연결 해제" : "연결") else { return }
        model.toggleLink()
        if model.linkFailed {
            model.linkFailed = false
            _ = alert("상태 표시줄 설정을 변경할 수 없습니다.", message: "~/.claude/settings.json 형식과 쓰기 권한을 확인하세요. 심볼릭 링크는 지원하지 않습니다.")
        }
    }

    @objc private func selectLocation() {
        let picker = NSOpenPanel()
        picker.title = "OpenCodex 위치 선택"
        picker.message = "OpenCodex.app 또는 ocx, opencodex 실행 파일을 선택하세요."
        picker.prompt = "선택"
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.resolvesAliases = false
        guard picker.runModal() == .OK, let url = picker.url else { return }
        guard OpenCodexLocation.command(at: url) != nil else {
            _ = alert("OpenCodex 실행 파일을 사용할 수 없습니다.",
                      message: "OpenCodex.app 또는 ocx, opencodex 파일을 선택하세요. 파일과 경로의 소유자 및 쓰기 권한을 확인하세요.")
            return
        }
        model?.setLocation(url)
    }

    private func status(_ agent: Agent, _ model: Dashboard) -> String {
        if model.hidden.contains(agent) { return "표시 꺼짐" }
        if model.loading.contains(agent) { return "조회 중…" }
        if model.source(agent) != .direct && model.command == nil && model.readings[agent] == nil {
            return "OpenCodex 위치 확인 필요"
        }
        if let error = model.errors[agent] { return error }
        if let accounts = model.pools[agent] {
            if model.account(agent)?.needsReauth == true { return "OpenCodex · 재인증 필요" }
            return "OpenCodex · 계정 \(accounts.count)개" + (model.limits(agent).isEmpty ? " · 한도 대기" : "")
        }
        if model.readings[agent] != nil { return agent == .claude ? "상태 표시줄" : "기본 CLI" }
        return "사용량 대기 중"
    }
}

import SwiftUI
import Combine

// Keep the upper edge anchored when new readings change the menu's height.
struct MenuPlacement {
    let visible: NSRect
    let anchor: NSRect

    private var top: CGFloat {
        min(visible.maxY, max(anchor.minY, visible.minY + 160)) - 6
    }

    var maximumHeight: CGFloat { min(720, top - visible.minY - 8) }

    func frame(for size: NSSize) -> NSRect {
        let left = max(visible.minX + 8, min(anchor.midX - size.width / 2, visible.maxX - size.width - 8))
        let height = min(ceil(size.height), maximumHeight)
        return NSRect(x: floor(left), y: top - height, width: size.width, height: height)
    }
}

// Menu controls must accept the click even while another application has focus.
private final class MenuHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class MenuWindow: NSPanel {
    static let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    override var canBecomeKey: Bool { true }
    let session = MenuSession()
    private(set) var openedAt: TimeInterval?
    private var localClick: Any?
    private var resetOnReopen = false

    private func cancelUnload() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(unloadMenu), object: nil)
    }

    func prepareForSettings() {
        guard openedAt != nil else { return }
        // Avoid laying out the hidden menu in the settings window's first frame.
        resetOnReopen = true
        session.disconnect(updateView: false)
    }

    func connect(_ model: Dashboard, at placement: MenuPlacement) {
        cancelUnload()
        // Finish the scroll reset deferred by prepareForSettings before reconnecting.
        if resetOnReopen {
            resetOnReopen = false
            session.objectWillChange.send()
        }
        contentView?.layoutSubtreeIfNeeded()
        session.connect(model, at: placement)
    }

    func present(_ view: NSView, at placement: MenuPlacement) {
        if contentView !== view { contentView = view }
        let target = placement.frame(for: view.intrinsicContentSize)
        if frame != target { setFrame(target, display: true) }

        openedAt = ProcessInfo.processInfo.systemUptime
        // Global monitors don't see clicks in Headroom's own settings window.
        localClick = NSEvent.addLocalMonitorForEvents(matching: Self.clicks) { [weak self] event in
            if let target = event.window, target !== self, target.canBecomeMain {
                self?.orderOut(nil)
            }
            return event
        }
        makeKeyAndOrderFront(nil)
    }

    override func orderOut(_ sender: Any?) {
        guard openedAt != nil else {
            super.orderOut(sender)
            return
        }
        openedAt = nil
        if let localClick { NSEvent.removeMonitor(localClick) }
        localClick = nil
        session.disconnect()
        super.orderOut(sender)
        // Rapid toggles share the SwiftUI hierarchy. Only the final close tears it down.
        perform(#selector(unloadMenu), with: nil, afterDelay: 0.25)
    }

    func invalidate() {
        if openedAt != nil { orderOut(nil) }
        cancelUnload()
        contentView = nil
    }

    @objc private func unloadMenu() {
        guard !isVisible, let view = contentView else { return }
        resetOnReopen = false
        // Flush the removal while the host is still attached to the window.
        session.unloadContent()
        view.layoutSubtreeIfNeeded()
        contentView = nil
    }

    override func cancelOperation(_ sender: Any?) { orderOut(nil) }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53 || (event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "w") {
            cancelOperation(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func resignKey() {
        super.resignKey()
        if isVisible && openedAt != nil { orderOut(nil) }
    }
}

@MainActor
final class MenuController: NSObject, NSApplicationDelegate {
    private let model: Dashboard
    private var loadedMenu: MenuWindow?

    private var menu: MenuWindow {
        if let loadedMenu { return loadedMenu }
        let menu = MenuWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: true)
        menu.isReleasedWhenClosed = false
        menu.isOpaque = false
        menu.backgroundColor = .clear
        menu.hasShadow = true
        menu.level = .popUpMenu
        menu.animationBehavior = .none
        menu.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        loadedMenu = menu
        return menu
    }

    // Recreating hosting views leaves behind AppKit KVO dependencies.
    private lazy var menuView = makeMenuView()
    private var item: NSStatusItem?
    private var outsideClick: AnyCancellable?
    private var subscription: AnyCancellable?
    private var iconUpdatePending = false
    private var displayedValues: [MenuValue]?

    init(model: Dashboard) {
        self.model = model
    }

    deinit {
        // AppKit can retain a hidden panel after the controller is gone.
        if let menu = loadedMenu {
            DispatchQueue.main.async { menu.invalidate() }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard item == nil else { return }
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item = status
        status.button?.target = self
        status.button?.action = #selector(toggleMenu(_:))
        status.button?.sendAction(on: .leftMouseDown)
        Updates.shared.start()
        refreshIcon()
        subscription = model.objectWillChange.sink { [weak self] _ in
            // A single refresh changes several published properties before the next run loop.
            guard let self, !self.iconUpdatePending else { return }
            self.iconUpdatePending = true
            DispatchQueue.main.async { [weak self] in self?.refreshIcon() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        outsideClick = nil
    }

    private func refreshIcon() {
        iconUpdatePending = false
        let values = model.menuValues
        guard values != displayedValues else { return }
        displayedValues = values
        let icon = Mark.status(values)
        item?.button?.image = icon
        item?.button?.toolTip = icon.accessibilityDescription
    }

    var isMenuVisible: Bool { loadedMenu?.isVisible == true }

    @objc func toggleMenu(_ button: NSButton) {
        if isMenuVisible {
            closeMenu()
            return
        }
        guard let parent = button.window, let screen = parent.screen ?? NSScreen.main else { return }
        model.update(menuOpened: true)
        let anchor = parent.convertToScreen(button.convert(button.bounds, to: nil))
        let placement = MenuPlacement(visible: screen.visibleFrame, anchor: anchor)
        let menu = self.menu
        menu.connect(model, at: placement)
        // A non-activating panel may never become key. Register once per controller:
        // rebuilding the global monitor on every open leaves CGSBacktrace records behind.
        if outsideClick == nil {
            let monitor = NSEvent.addGlobalMonitorForEvents(matching: MenuWindow.clicks) { [weak self] event in
                self?.handleOutsideClick(event)
            }
            if let monitor { outsideClick = AnyCancellable { NSEvent.removeMonitor(monitor) } }
        }
        menu.present(menuView, at: placement)
    }

    func handleOutsideClick(_ event: NSEvent) {
        // Ignore clicks while closed and events queued before this presentation.
        guard let openedAt = loadedMenu?.openedAt, event.timestamp >= openedAt else { return }
        closeMenu()
    }

    private func makeMenuView() -> NSView {
        let window = menu
        // Placement constrains the visible menu. Let the hidden scroll area fit all cards.
        let content = Panel(model: model, session: window.session, maxHeight: .infinity, dismiss: { [weak self] in
            self?.closeMenu()
        }, openSettings: { [weak self] in
            self?.openSettings()
        })
        .fixedSize()
        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { [weak window] size in
            guard let window, let placement = window.session.placement, size.width > 0, size.height > 0 else { return }
            let frame = placement.frame(for: size)
            if window.frame != frame { window.setFrame(frame, display: true) }
        }
        let view = MenuHost(rootView: content)
        view.sizingOptions = [.intrinsicContentSize]
        return view
    }

    func closeMenu() {
        loadedMenu?.orderOut(nil)
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        closeMenu()
    }

    func openSettings() {
        loadedMenu?.prepareForSettings()
        SettingsWindow.show(model)
        if isMenuVisible { closeMenu() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

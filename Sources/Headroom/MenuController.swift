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

    func present(_ view: NSView, at placement: MenuPlacement) {
        // A fast reopen can precede the previous orderOut completion.
        if contentView === view { contentView = nil }
        let size = view.intrinsicContentSize
        contentView = view
        setFrame(placement.frame(for: size), display: true)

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
        openedAt = nil
        if let localClick { NSEvent.removeMonitor(localClick) }
        localClick = nil
        session.disconnect()
        // Keep the SwiftUI teardown off the path that presents the settings window.
        NSAnimationContext.runAnimationGroup { _ in
            super.orderOut(sender)
        } completionHandler: { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard let self, !isVisible, let view = contentView else { return }
                // Flush card removal while the host is still attached to the panel.
                session.removeCards()
                view.layoutSubtreeIfNeeded()
                contentView = nil
            }
        }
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
    private lazy var menu: MenuWindow = {
        let menu = MenuWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: true)
        menu.isReleasedWhenClosed = false
        menu.isOpaque = false
        menu.backgroundColor = .clear
        menu.hasShadow = true
        menu.level = .popUpMenu
        menu.animationBehavior = .none
        menu.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        return menu
    }()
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

    var isMenuVisible: Bool { menu.isVisible }

    @objc func toggleMenu(_ button: NSButton) {
        if isMenuVisible {
            closeMenu()
            return
        }
        guard let parent = button.window, let screen = parent.screen ?? NSScreen.main else { return }
        model.update(menuOpened: true)
        let anchor = parent.convertToScreen(button.convert(button.bounds, to: nil))
        let placement = MenuPlacement(visible: screen.visibleFrame, anchor: anchor)
        menu.session.connect(model, at: placement)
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
        guard let openedAt = menu.openedAt, event.timestamp >= openedAt else { return }
        closeMenu()
    }

    private func makeMenuView() -> NSView {
        let window = menu
        let content = Panel(model: model, session: window.session, dismiss: { [weak self] in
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
        menu.orderOut(nil)
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        closeMenu()
    }

    func openSettings() {
        SettingsWindow.show(model)
        if isMenuVisible { closeMenu() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

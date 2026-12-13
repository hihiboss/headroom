import SwiftUI
import Combine

@MainActor
final class MenuController: NSObject, NSApplicationDelegate {
    private let model: Dashboard
    private let popover = NSPopover()
    private var item: NSStatusItem?
    private var subscription: AnyCancellable?

    init(model: Dashboard) {
        self.model = model
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard item == nil else { return }
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item = status
        status.button?.target = self
        status.button?.action = #selector(toggleMenu(_:))
        popover.behavior = .transient
        popover.animates = false
        let panel = Panel(model: model) { [weak self] in self?.openSettings() }
        popover.contentViewController = NSHostingController(rootView: panel.fixedSize())
        refreshIcon()
        subscription = model.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.refreshIcon() }
        }
    }

    private func refreshIcon() {
        let icon = Mark.status(model.menuValues)
        item?.button?.image = icon
        item?.button?.toolTip = icon.accessibilityDescription
    }

    var isMenuVisible: Bool { popover.isShown }

    @objc func toggleMenu(_ button: NSButton) {
        if popover.isShown {
            popover.close()
        } else {
            model.update(menuOpened: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    func openSettings() {
        // Finish the button event before tearing down its popover or changing key windows.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.popover.close()
            SettingsWindow.show(self.model)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

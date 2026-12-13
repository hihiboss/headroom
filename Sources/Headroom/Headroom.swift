import AppKit

@main
@MainActor
struct Headroom {
    static func main() {
        let app = NSApplication.shared
        let controller = MenuController(model: Dashboard())
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}

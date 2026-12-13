import SwiftUI
import Usage

@main
struct Headroom: App {
    @StateObject private var model = Dashboard()

    var body: some Scene {
        MenuBarExtra {
            Panel(model: model).onAppear { model.update() }
        } label: {
            Image(nsImage: Mark.status(model.menuValues)).renderingMode(.original)
        }
        .menuBarExtraStyle(.window)
    }
}

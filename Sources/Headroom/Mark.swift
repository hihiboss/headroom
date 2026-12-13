import SwiftUI
import Usage

extension Agent {
    func artwork(dark: Bool) -> NSImage {
        let file = switch self {
        case .codex: dark ? "CodexDark" : "Codex"
        case .claude: "ClaudeCode"
        case .gemini: "Antigravity"
        }
        guard let url = Bundle.main.url(forResource: file, withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return NSImage() }
        return image
    }
}

enum Mark {
    @MainActor static func status(_ values: [(Agent, String)]) -> NSImage {
        guard !values.isEmpty else { return menu }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let entries = values.map { agent, value in
            (agent, value as NSString, ceil((value as NSString).size(withAttributes: [.font: font]).width))
        }
        let width = entries.reduce(CGFloat.zero) { $0 + $1.2 + 29 } - 8
        let image = NSImage(size: NSSize(width: width, height: 20), flipped: false) { _ in
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            var x: CGFloat = 0
            for (agent, value, textWidth) in entries {
                let rect = NSRect(x: x, y: 0, width: 20, height: 20)
                NSGraphicsContext.saveGraphicsState()
                let iconRect = agent == .claude ? rect.insetBy(dx: 2, dy: 2) : rect
                if agent == .claude { NSBezierPath(roundedRect: iconRect, xRadius: 4, yRadius: 4).addClip() }
                agent.artwork(dark: dark).draw(in: iconRect)
                NSGraphicsContext.restoreGraphicsState()
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
                value.draw(at: NSPoint(x: x + 21, y: (20 - value.size(withAttributes: attrs).height) / 2), withAttributes: attrs)
                x += 29 + textWidth
            }
            return true
        }
        image.accessibilityDescription = values.map { $0.0.rawValue + " " + $0.1 + " 남음" }.joined(separator: ", ")
        return image
    }

    @MainActor static let menu: NSImage = {
        guard let url = Bundle.main.url(forResource: "HeadroomBadge", withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return NSApp.applicationIconImage }
        image.size = NSSize(width: 21, height: 21)
        image.accessibilityDescription = "Headroom"
        return image
    }()
}

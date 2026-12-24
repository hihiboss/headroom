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

    // Draw only the glyph. The app artwork includes an opaque tile behind it.
    fileprivate func drawStatusGlyph(at x: CGFloat) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: x, y: 0)
        context.setFillColor(NSColor.black.cgColor)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        switch self {
        case .codex:
            context.move(to: CGPoint(x: 5, y: 4))
            context.addCurve(to: CGPoint(x: 5, y: 14), control1: CGPoint(x: -1, y: 5), control2: CGPoint(x: 0, y: 13))
            context.addCurve(to: CGPoint(x: 15, y: 14), control1: CGPoint(x: 6, y: 19), control2: CGPoint(x: 14, y: 19))
            context.addCurve(to: CGPoint(x: 15, y: 4), control1: CGPoint(x: 21, y: 14), control2: CGPoint(x: 21, y: 5))
            context.addCurve(to: CGPoint(x: 5, y: 4), control1: CGPoint(x: 14, y: 1), control2: CGPoint(x: 6, y: 1))
            context.fillPath()
            context.setBlendMode(.clear)
            context.setLineWidth(1.6)
            context.addLines(between: [CGPoint(x: 6, y: 12.5), CGPoint(x: 8, y: 10), CGPoint(x: 6, y: 7.5)])
            context.move(to: CGPoint(x: 10.5, y: 7.5))
            context.addLine(to: CGPoint(x: 14, y: 7.5))
            context.strokePath()
        case .claude:
            context.translateBy(x: 10, y: 10)
            context.setLineWidth(1.7)
            for angle in [10, 51, 83, 115, 149, 180, 211, 231, 264, 289, 318, 347] {
                let radians = CGFloat(angle) * .pi / 180
                context.move(to: .zero)
                context.addLine(to: CGPoint(x: 7.5 * cos(radians), y: 7.5 * sin(radians)))
            }
            context.strokePath()
        case .gemini:
            context.move(to: CGPoint(x: 1, y: 3))
            context.addCurve(to: CGPoint(x: 10, y: 18), control1: CGPoint(x: 6, y: 9), control2: CGPoint(x: 5, y: 18))
            context.addCurve(to: CGPoint(x: 19, y: 3), control1: CGPoint(x: 15, y: 18), control2: CGPoint(x: 14, y: 9))
            context.addCurve(to: CGPoint(x: 10, y: 10), control1: CGPoint(x: 17, y: -1), control2: CGPoint(x: 15, y: 10))
            context.addCurve(to: CGPoint(x: 1, y: 3), control1: CGPoint(x: 5, y: 10), control2: CGPoint(x: 3, y: -1))
            context.fillPath()
        }
    }
}

enum Mark {
    @MainActor static func status(_ values: [MenuValue]) -> NSImage {
        guard !values.isEmpty else {
            let gauge = NSImage(systemSymbolName: "speedometer", accessibilityDescription: "Headroom")!
            gauge.isTemplate = true
            return gauge
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let resetFont = NSFont.monospacedDigitSystemFont(ofSize: 8, weight: .medium)
        let entries = values.map { value in
            let icons = [value.weekly ? "calendar" : nil, value.countdown ? "clock.arrow.circlepath" : nil].compactMap { $0 }
            let reset = value.reset as NSString?
            let width = ceil(max((value.text as NSString).size(withAttributes: [.font: font]).width,
                                 reset?.size(withAttributes: [.font: resetFont]).width ?? 0))
            return (value.agent, icons, value.text as NSString, width, reset)
        }
        let width = entries.reduce(CGFloat.zero) { $0 + $1.3 + 29 + CGFloat($1.1.count * 16) } - 8
        let image = NSImage(size: NSSize(width: width, height: 20), flipped: false) { _ in
            var x: CGFloat = 0
            for (agent, icons, value, textWidth, reset) in entries {
                agent.drawStatusGlyph(at: x)
                for name in icons {
                    let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
                        .applying(.init(paletteColors: [.black]))
                    let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
                    icon?.draw(in: NSRect(x: x + 21, y: 3, width: 14, height: 14))
                    x += 16
                }
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
                if let reset {
                    // Position both lines by baseline so they fit the 20-point menu bar image.
                    value.draw(at: NSPoint(x: x + 21, y: 10 + font.descender), withAttributes: attrs)
                    reset.draw(at: NSPoint(x: x + 21, y: 2 + resetFont.descender),
                               withAttributes: [.font: resetFont, .foregroundColor: NSColor.black])
                } else {
                    value.draw(at: NSPoint(x: x + 21, y: (20 - value.size(withAttributes: attrs).height) / 2), withAttributes: attrs)
                }
                x += 29 + textWidth
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = values.map(\.description).joined(separator: ", ")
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

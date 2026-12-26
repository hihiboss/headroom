import SwiftUI
import Usage

extension Agent {
    func artwork(dark: Bool) -> NSImage {
        let file = switch self {
        case .codex: dark ? "CodexDark" : "Codex"
        case .claude: "ClaudeCode"
        case .gemini: "Antigravity"
        }
        return NSImage(named: file) ?? NSImage()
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
            context.setStrokeColor(NSColor.black.cgColor)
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
    private static func drawWeeklyBadge(at x: CGFloat) {
        let config = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
            .applying(.init(paletteColors: [.black]))
        guard let calendar = NSImage(systemSymbolName: "calendar", accessibilityDescription: nil)?.withSymbolConfiguration(config),
              let context = NSGraphicsContext.current?.cgContext else { return }
        // Cut a transparent border out of the provider glyph for either menu bar appearance.
        context.saveGState()
        context.setBlendMode(.clear)
        context.addPath(CGPath(roundedRect: CGRect(x: x + 9, y: 0, width: 13, height: 11.5),
                               cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
        context.fillPath()
        context.restoreGState()
        calendar.draw(in: NSRect(x: x + 9.5, y: 0, width: 12, height: 11))
    }

    @MainActor static func status(_ values: [MenuValue]) -> NSImage {
        guard !values.isEmpty else {
            let gauge = NSImage(systemSymbolName: "speedometer", accessibilityDescription: "Headroom")!
            gauge.isTemplate = true
            return gauge
        }
        let usageFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        let exhaustedFont = NSFont.systemFont(ofSize: 10, weight: .semibold)
        let resetFont = NSFont.systemFont(ofSize: 9, weight: .medium, width: .condensed)
        func measure(_ text: String, font: NSFont) -> (text: NSString, font: NSFont, size: NSSize) {
            let string = text as NSString
            return (string, font, string.size(withAttributes: [.font: font]))
        }
        // Reserve a full percentage and time so the next agent stays put across updates.
        let columnWidth = ceil(max(measure("100%", font: usageFont).size.width,
                                   measure("23h 59m", font: resetFont).size.width))
        let entries = values.map { value in
            let reset = value.reset.map { measure($0, font: resetFont) }
            var primary = measure(value.text, font: value.countdown ? exhaustedFont : usageFont)
            if primary.size.width > columnWidth {
                // Fit the stale marker in the column. Only unusually long counts need more space.
                primary = measure(value.text, font: .systemFont(ofSize: 11, weight: .semibold, width: .condensed))
            }
            let width = ceil(max(columnWidth, primary.size.width, reset?.size.width ?? 0))
            return (value: value, primary: primary, reset: reset, width: width)
        }
        let glyphWidth: CGFloat = 21
        let spacing: CGFloat = 8
        let width = entries.reduce(CGFloat.zero) { $0 + glyphWidth + $1.width + spacing } - spacing
        let image = NSImage(size: NSSize(width: width, height: 20), flipped: false) { _ in
            var x: CGFloat = 0
            for (value, primary, reset, textWidth) in entries {
                value.agent.drawStatusGlyph(at: x)
                if value.weekly { drawWeeklyBadge(at: x) }
                let center = x + glyphWidth + textWidth / 2
                let primaryY = reset == nil ? (20 - primary.size.height) / 2 : 10.5 + primary.font.descender
                let attrs: [NSAttributedString.Key: Any] = [.font: primary.font, .foregroundColor: NSColor.black]
                primary.text.draw(at: NSPoint(x: center - primary.size.width / 2, y: primaryY), withAttributes: attrs)
                if let reset {
                    let color = NSColor.black.withAlphaComponent(value.countdown ? 1 : 0.8)
                    reset.text.draw(at: NSPoint(x: center - reset.size.width / 2, y: 2 + reset.font.descender),
                                    withAttributes: [.font: reset.font, .foregroundColor: color])
                }
                x += glyphWidth + textWidth + spacing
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

import AppKit

/// The app icon in outline: the word on its marker, and the translation in the bubble above it.
/// The shapes and letters are the same as in `Tools/render_icon.swift`.
@MainActor
enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            outline(NSRect(x: 3, y: 8, width: 12, height: 10), radius: 2.5)
            letter("š", size: 8.8, center: CGPoint(x: 9, y: 13))
            outline(NSRect(x: 0, y: 0, width: 18, height: 7), radius: 1.5)
            letter("s", size: 8, center: CGPoint(x: 9, y: 3.5))
            return true
        }
        // The system then gives it the colour of the menu bar.
        image.isTemplate = true
        image.accessibilityDescription = "Gloss"
        return image
    }()

    private nonisolated static func outline(_ frame: NSRect, radius: CGFloat) {
        // The line is one point wide and lies inside the frame, on whole pixels.
        let path = NSBezierPath(roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5)
        NSColor.black.setStroke()
        path.stroke()
    }

    /// Centres a letter on a point by its drawn shape, not by its line height.
    private nonisolated static func letter(_ text: String, size: CGFloat, center: CGPoint) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let font = NSFont(name: "Georgia-Bold", size: size) ?? .boldSystemFont(ofSize: size)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.black]))
        let box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textPosition = CGPoint(x: center.x - box.midX, y: center.y - box.midY)
        CTLineDraw(line, context)
    }
}

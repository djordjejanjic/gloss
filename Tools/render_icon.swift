// Draws the layers of the app icon. Run: swift Tools/render_icon.swift
import AppKit

let assets = URL(filePath: "Resources/AppIcon.icon/Assets")
let ink = NSColor(srgbRed: 0.11, green: 0.11, blue: 0.11, alpha: 1)
let marker = NSColor(srgbRed: 1, green: 0.85, blue: 0.32, alpha: 1)

func layer(_ name: String, _ draw: () -> Void) throws {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        .retagging(with: .sRGB)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    draw()
    try bitmap.representation(using: .png, properties: [:])!.write(to: assets.appending(path: name))
}

/// Centres a letter on a point by its drawn shape, not by its line height.
func letter(_ text: String, size: CGFloat, color: NSColor, center: CGPoint) {
    let string = NSAttributedString(string: text, attributes: [.font: NSFont(name: "Georgia-Bold", size: size)!, .foregroundColor: color])
    let line = CTLineCreateWithAttributedString(string)
    let context = NSGraphicsContext.current!.cgContext
    let box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    context.textPosition = CGPoint(x: center.x - box.midX, y: center.y - box.midY)
    CTLineDraw(line, context)
}

try layer("word.png") {
    marker.setFill()
    NSBezierPath(roundedRect: NSRect(x: 172, y: 150, width: 680, height: 300), xRadius: 26, yRadius: 26).fill()
    letter("s", size: 400, color: ink, center: CGPoint(x: 512, y: 300))
}
try layer("bubble.png") {
    ink.setFill()
    NSBezierPath(roundedRect: NSRect(x: 292, y: 496, width: 440, height: 372), xRadius: 62, yRadius: 62).fill()
    letter("š", size: 340, color: .white, center: CGPoint(x: 512, y: 682))
}

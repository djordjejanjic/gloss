import AppKit
import XCTest

/// The fast recognition needs no preparation, so these tests also pass on a Mac that was never prepared.
final class ReaderTests: XCTestCase {
    private let text = "Never before had men felt real confidence that peace was permanent. The fear that a diplomatic "
        + "cold war might metamorphose into a hot fight, with death and destruction to soldiers and civilians alike, was gone."
    private let size = CGSize(width: 460, height: 260)

    func testReadsBookText() async throws {
        for font in ["Georgia", "Palatino-Roman", "Helvetica"] {
            try await check(font: font, ink: .black, paper: .white)
        }
    }

    func testReadsDarkPages() async throws {
        try await check(font: "Georgia", ink: NSColor(white: 0.7, alpha: 1), paper: .black)
    }

    func testWordsAreWhereTheyAreDrawn() async throws {
        let page = try await Reader.readFast(picture(font: "Georgia", ink: .black, paper: .white), in: .english, size: size, origin: CGPoint(x: 1000, y: 500))
        let first = try XCTUnwrap(page.lines.first?.words.first)
        XCTAssertEqual(first.text, "Never")
        XCTAssertEqual(first.rect.minX, 1020, accuracy: 4)
        XCTAssertEqual(first.rect.maxY, 500 + size.height - 20, accuracy: 10)
        XCTAssertEqual(page.word(at: CGPoint(x: 1030, y: first.rect.midY))?.line, 0)
    }

    private func check(font: String, ink: NSColor, paper: NSColor) async throws {
        let page = try await Reader.readFast(picture(font: font, ink: ink, paper: paper), in: .english, size: size)
        let words = page.lines.flatMap(\.words).map(\.text)
        let missed = text.split(separator: " ").map(String.init).filter { !words.contains($0) }
        XCTAssertLessThanOrEqual(missed.count, 2, "\(font) missed \(missed)")
    }

    private func picture(font: String, ink: NSColor, paper: NSColor) -> CGImage {
        let context = CGContext(
            data: nil, width: Int(size.width) * 2, height: Int(size.height) * 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
        context.scaleBy(x: 2, y: 2)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        paper.setFill()
        NSRect(origin: .zero, size: size).fill()
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 5
        NSAttributedString(string: text, attributes: [.font: NSFont(name: font, size: 16)!, .foregroundColor: ink, .paragraphStyle: style])
            .draw(in: NSRect(origin: .zero, size: size).insetBy(dx: 20, dy: 20))
        return context.makeImage()!
    }
}

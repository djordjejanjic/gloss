import AppKit
import ScreenCaptureKit
import Vision

/// Reads words from the screen with Apple's on-device text recognition. This is for text that can't be selected,
/// such as figure labels and scanned pages. The picture is never saved or sent.
enum Reader {
    /// The languages books can be in. All use the Latin alphabet, so one model reads them.
    private static let languages = ["en-US", "de-DE", "fr-FR", "it-IT", "es-ES", "pt-BR"].map { Locale.Language(identifier: $0) }

    /// False until macOS has prepared the model.
    @MainActor private(set) static var isReady = false

    /// The part of a screen or picture to read: the words, and enough around them for the sentence and the column.
    static func region(around words: CGRect, in size: CGSize) -> CGRect {
        words.insetBy(dx: -700, dy: -300).intersection(CGRect(origin: .zero, size: size)).integral
    }

    /// Reads the part of a screen around the words. All places are measured from the bottom left of the screen.
    @MainActor
    static func read(_ screen: NSScreen, around words: CGRect) async throws -> Page {
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == id }) else {
            throw TranslationError("This screen can't be read.")
        }
        let ours = content.applications.filter { $0.processID == getpid() }
        let filter = SCContentFilter(display: display, excludingApplications: ours, exceptingWindows: [])
        let configuration = SCStreamConfiguration()
        // Small text on a 1x display is read more reliably when enlarged.
        let scale = max(screen.backingScaleFactor, 2)
        let region = region(around: words, in: screen.frame.size)
        // Here the place is measured from the top.
        configuration.sourceRect = CGRect(
            x: region.minX, y: screen.frame.height - region.maxY, width: region.width, height: region.height)
        configuration.width = Int(region.width * scale)
        configuration.height = Int(region.height * scale)
        // Without this, a 1x display is not enlarged: its picture fills only one corner, and every word is in the wrong place.
        configuration.scalesToFit = true
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return try await read(image, size: region.size, origin: region.origin)
    }

    static func read(_ image: CGImage, size: CGSize, origin: CGPoint = .zero) async throws -> Page {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Not automatic detection: that loads a second model, which stalls the first page by half a minute.
        request.recognitionLanguages = languages
        let observations = try await request.perform(on: image)
        let fragments = observations.compactMap { line(from: $0, size: size, origin: origin) }
        return Page(fragments: fragments)
    }

    /// The first recognition after an install takes about half a minute while macOS prepares the model. Do it at launch.
    static func warmUp() async {
        let context = CGContext(
            data: nil, width: 200, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 60))
        context.textPosition = CGPoint(x: 10, y: 20)
        let text = NSAttributedString(string: "Gloss", attributes: [.font: NSFont.systemFont(ofSize: 32)])
        CTLineDraw(CTLineCreateWithAttributedString(text), context)
        _ = try? await read(context.makeImage()!, size: CGSize(width: 200, height: 60))
        await MainActor.run { isReady = true }
    }

    private static func line(from observation: RecognizedTextObservation, size: CGSize, origin: CGPoint) -> Line? {
        guard let candidate = observation.topCandidates(1).first else { return nil }
        let text = candidate.string
        let words = text.split(whereSeparator: \.isWhitespace).compactMap { part -> Word? in
            guard let box = candidate.boundingBox(for: part.startIndex..<part.endIndex)?.boundingBox.cgRect else { return nil }
            let rect = CGRect(x: origin.x + box.minX * size.width, y: origin.y + box.minY * size.height,
                              width: box.width * size.width, height: box.height * size.height)
            return Word(text: String(part), rect: rect)
        }
        return words.isEmpty ? nil : Line(words: words)
    }
}

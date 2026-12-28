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

    @MainActor
    static func read(_ screen: NSScreen) async throws -> Page {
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
        configuration.width = Int(screen.frame.width * scale)
        configuration.height = Int(screen.frame.height * scale)
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return try await read(image, size: screen.frame.size)
    }

    static func read(_ image: CGImage, size: CGSize) async throws -> Page {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Not automatic detection: that loads a second model, which stalls the first page by half a minute.
        request.recognitionLanguages = languages
        let observations = try await request.perform(on: image)
        let fragments = observations.compactMap { line(from: $0, size: size) }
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

    private static func line(from observation: RecognizedTextObservation, size: CGSize) -> Line? {
        guard let candidate = observation.topCandidates(1).first else { return nil }
        let text = candidate.string
        let words = text.split(whereSeparator: \.isWhitespace).compactMap { part -> Word? in
            guard let box = candidate.boundingBox(for: part.startIndex..<part.endIndex)?.boundingBox.cgRect else { return nil }
            let rect = CGRect(x: box.minX * size.width, y: box.minY * size.height,
                              width: box.width * size.width, height: box.height * size.height)
            return Word(text: String(part), rect: rect)
        }
        return words.isEmpty ? nil : Line(words: words)
    }
}

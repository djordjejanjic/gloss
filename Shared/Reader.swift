import CoreText
import Foundation
import Vision

/// Reads words from a picture of the screen with Apple's on-device text recognition. The picture is never saved or sent.
enum Reader {
    /// The languages books can be in. All use the Latin alphabet, so one model reads them.
    private static let languages = ["en-US", "de-DE", "fr-FR", "it-IT", "es-ES", "pt-BR"].map { Locale.Language(identifier: $0) }

    /// False until the system has prepared the model.
    @MainActor private(set) static var isReady = false

    /// `origin` is the place of the picture on the screen, when it shows only a part of it.
    static func read(_ image: CGImage, size: CGSize, origin: CGPoint = .zero) async throws -> Page {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Not automatic detection: that loads a second model, which stalls the first page by half a minute.
        request.recognitionLanguages = languages
        let observations = try await request.perform(on: image)
        let fragments = observations.compactMap { line(from: $0, size: size, origin: origin) }
        return Page(fragments: fragments)
    }

    /// The first recognition after an install takes about half a minute while the system prepares the model. Do it at launch.
    static func warmUp() async {
        let context = CGContext(
            data: nil, width: 200, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 60))
        context.textPosition = CGPoint(x: 10, y: 20)
        let font = CTFontCreateWithName("Helvetica" as CFString, 32, nil)
        let text = NSAttributedString(string: "Gloss", attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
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

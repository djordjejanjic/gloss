import CoreText
import Foundation
import Vision

/// Reads words from a picture of the screen with Apple's on-device text recognition. The picture is never saved or sent.
///
/// The accurate recognition runs on the Neural Engine. The system prepares it first, which takes about half a minute. It deletes
/// the prepared files again when the disk is almost full, and then the accurate recognition is slow and can fail, also hours later.
/// The fast recognition needs no preparation. It reads the page whenever the accurate one cannot.
enum Reader {
    private static let accurate = AccurateReader()

    /// Call this at launch, so that the accurate recognition is ready for the first page.
    static func prepare() async {
        await accurate.prepare()
    }

    /// `origin` is the place of the picture on the screen, when it shows only a part of it.
    static func read(_ image: CGImage, size: CGSize, origin: CGPoint = .zero) async throws -> Page {
        if let lines = await accurate.read(image) { return page(lines, size: size, origin: origin) }
        return try await readFast(image, size: size, origin: origin)
    }

    static func readFast(_ image: CGImage, size: CGSize, origin: CGPoint = .zero) async throws -> Page {
        do {
            return page(try await recognizeFast(enlarged(image, size: size)), size: size, origin: origin)
        } catch {
            throw TranslationError("Gloss can't read the text here. Try again.")
        }
    }

    /// The fast recognition misses fewer words when the letters are large. It needs no colours.
    private static func enlarged(_ image: CGImage, size: CGSize) -> CGImage {
        let scale = 6 * size.width / CGFloat(image.width)
        guard scale > 1, let context = CGContext(
            data: nil, width: Int(CGFloat(image.width) * scale), height: Int(CGFloat(image.height) * scale), bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
        return context.makeImage() ?? image
    }

    /// Places in `lines` are fractions of the picture. This puts them on the screen.
    private static func page(_ lines: [Line], size: CGSize, origin: CGPoint) -> Page {
        Page(fragments: lines.map { line in
            Line(words: line.words.map { word in
                Word(text: word.text, rect: CGRect(
                    x: origin.x + word.rect.minX * size.width, y: origin.y + word.rect.minY * size.height,
                    width: word.rect.width * size.width, height: word.rect.height * size.height))
            })
        })
    }

    /// The languages books can be in. All use the Latin alphabet, so one model reads them.
    /// Not automatic detection: that loads a second model, which stalls the first page by half a minute.
    private static let languages = ["en-US", "de-DE", "fr-FR", "it-IT", "es-ES", "pt-BR"]

    fileprivate static func recognizeAccurately(_ image: CGImage) async throws -> [Line] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages.map { Locale.Language(identifier: $0) }
        return try await request.perform(on: image).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return line(candidate.string) { candidate.boundingBox(for: $0)?.boundingBox.cgRect }
        }
    }

    /// This uses the older interface of Vision, for two reasons. In macOS 27, the fast recognition of the new one finds no text.
    /// And in one interface, a request waits while the system prepares the accurate recognition for another.
    private static func recognizeFast(_ image: CGImage) async throws -> [Line] {
        try await withCheckedThrowingContinuation { continuation in
            // The recognition blocks its thread, so it does not run on one that other tasks need.
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = .fast
                    request.recognitionLanguages = languages
                    request.usesLanguageCorrection = true
                    try VNImageRequestHandler(cgImage: image).perform([request])
                    return (request.results ?? []).compactMap { observation in
                        guard let candidate = observation.topCandidates(1).first else { return nil }
                        return line(candidate.string) { try? candidate.boundingBox(for: $0)?.boundingBox }
                    }
                })
            }
        }
    }

    private static func line(_ text: String, box: (Range<String.Index>) -> CGRect?) -> Line? {
        let words = text.split(whereSeparator: \.isWhitespace).compactMap { part in
            box(part.startIndex..<part.endIndex).map { Word(text: String(part), rect: $0) }
        }
        return words.isEmpty ? nil : Line(words: words)
    }
}

/// The accurate recognition, and whether it can be used now.
private actor AccurateReader {
    private var isReady = false
    private var lastPreparation: ContinuousClock.Instant?

    /// Reads a small picture, because the system prepares the models at their first use.
    func prepare() async {
        // On an almost full disk each preparation can fail, so there is a pause between them.
        if let lastPreparation, .now - lastPreparation < .seconds(900) { return }
        lastPreparation = .now
        isReady = (try? await Reader.recognizeAccurately(Self.sample)) != nil
    }

    /// The lines, or nil when they do not come soon.
    func read(_ image: CGImage) async -> [Line]? {
        guard isReady else {
            Task { await prepare() }
            return nil
        }
        // The recognition cannot be stopped, so this does not wait for it to end.
        let (answers, answer) = AsyncStream.makeStream(of: [Line]?.self)
        Task { answer.yield(try? await Reader.recognizeAccurately(image)) }
        Task {
            try? await Task.sleep(for: .seconds(3))
            answer.yield(nil)
        }
        let lines = await answers.first { _ in true } ?? nil
        if lines == nil {
            isReady = false
            lastPreparation = .now
        }
        return lines
    }

    private static let sample: CGImage = {
        let context = CGContext(
            data: nil, width: 200, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 60))
        context.textPosition = CGPoint(x: 10, y: 20)
        let font = CTFontCreateWithName("Helvetica" as CFString, 32, nil)
        let text = NSAttributedString(string: "Gloss", attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        CTLineDraw(CTLineCreateWithAttributedString(text), context)
        return context.makeImage()!
    }()
}

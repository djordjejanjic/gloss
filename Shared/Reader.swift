import CoreText
import Foundation
import Vision

/// Reads words from a picture of the screen with Apple's on-device text recognition. The picture is never saved or sent.
///
/// The accurate recognition runs on the Neural Engine. The system prepares it first, which takes about half a minute. It deletes
/// the prepared files again when the disk is almost full, and then the accurate recognition is slow and can fail, also hours later.
/// The fast recognition needs no preparation, but knows few languages. It reads the page whenever the accurate one cannot.
enum Reader {
    private static let accurate = AccurateReader()

    /// Call this at launch and when the language changes, so that the accurate recognition is ready for the first page.
    /// The answer is false when the accurate recognition cannot be used.
    @discardableResult
    static func prepare(for language: BookLanguage) async -> Bool {
        await accurate.prepare(for: language)
    }

    /// `points` are the places where the words must be. `origin` is the place of the picture on the screen, when it shows only
    /// a part of it.
    static func read(
        _ image: CGImage, in language: BookLanguage, size: CGSize, origin: CGPoint = .zero, wordsAt points: [CGPoint] = []
    ) async throws -> Page {
        guard let lines = try await accurate.read(image, in: language) else {
            return try await readFast(image, in: language, size: size, origin: origin)
        }
        let page = page(lines, size: size, origin: origin)
        // Rarely, the accurate recognition leaves out text and reports no error, mostly when the picture is almost empty.
        func hasWords(_ page: Page) -> Bool {
            points.isEmpty ? !page.lines.isEmpty : points.contains { page.word(at: $0) != nil }
        }
        if !hasWords(page), language.hasFastRecognition,
           let second = try? await readFast(image, in: language, size: size, origin: origin), hasWords(second) { return second }
        return page
    }

    static func readFast(_ image: CGImage, in language: BookLanguage, size: CGSize, origin: CGPoint = .zero) async throws -> Page {
        do {
            return page(try await recognizeFast(enlarged(image, size: size), in: language), size: size, origin: origin)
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
                    width: word.rect.width * size.width, height: word.rect.height * size.height), isJoined: word.isJoined)
            })
        })
    }

    fileprivate static func recognizeAccurately(_ image: CGImage, in language: BookLanguage) async throws -> [Line] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Not automatic detection: that loads a second model, which stalls the first page by half a minute.
        request.recognitionLanguages = language.recognized.map { Locale.Language(identifier: $0) }
        return try await request.perform(on: image).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return line(candidate.string) { candidate.boundingBox(for: $0)?.boundingBox.cgRect }
        }
    }

    /// This uses the older interface of Vision, for two reasons. In macOS 27, the fast recognition of the new one finds no text.
    /// And in one interface, a request waits while the system prepares the accurate recognition for another.
    private static func recognizeFast(_ image: CGImage, in language: BookLanguage) async throws -> [Line] {
        try await withCheckedThrowingContinuation { continuation in
            // The recognition blocks its thread, so it does not run on one that other tasks need.
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = .fast
                    request.recognitionLanguages = language.recognized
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
        let words = text.split(whereSeparator: \.isWhitespace).flatMap { part in
            BookText.words(in: part).compactMap { range in
                box(range).map { Word(text: String(text[range]), rect: $0, isJoined: range.lowerBound > part.startIndex) }
            }
        }
        return words.isEmpty ? nil : Line(words: words)
    }
}

/// The accurate recognition, and for which languages it can be used now.
private actor AccurateReader {
    private enum State {
        case preparing(since: ContinuousClock.Instant, Task<Bool, Never>)
        case ready
        case failed(at: ContinuousClock.Instant)
    }
    private var states: [BookLanguage: State] = [:]

    /// Reads a small picture, because the system prepares the models at their first use.
    func prepare(for language: BookLanguage) async -> Bool {
        if let task = preparation(for: language) { return await task.value }
        if case .ready = states[language] { return true }
        return false
    }

    /// The preparation that runs now, or nil when there is none.
    @discardableResult
    private func preparation(for language: BookLanguage) -> Task<Bool, Never>? {
        switch states[language] {
        case .ready: return nil
        case .preparing(_, let task): return task
        // On an almost full disk each preparation can fail, so there is a pause between them.
        case .failed(let time) where language.hasFastRecognition && .now - time < .seconds(900): return nil
        case .failed, nil: break
        }
        let task = Task {
            let isReady = (try? await Reader.recognizeAccurately(Self.sample(of: language), in: language)) != nil
            states[language] = isReady ? .ready : .failed(at: .now)
            return isReady
        }
        states[language] = .preparing(since: .now, task)
        return task
    }

    /// The lines, or nil when the fast recognition must read the picture.
    func read(_ image: CGImage, in language: BookLanguage) async throws -> [Line]? {
        var hasFailed = false
        if case .failed = states[language] { hasFailed = true }
        preparation(for: language)
        if case .preparing(let start, let task) = states[language] {
            // Usually the prepared files are there, and loading them after a launch takes a moment. Making them takes much longer.
            _ = await value(within: .seconds(2) - (.now - start)) { await task.value }
        }
        guard case .ready = states[language] else {
            if language.hasFastRecognition { return nil }
            throw TranslationError(hasFailed
                ? "macOS could not get ready to read \(language.name). This can happen when the disk is almost full. Gloss is trying again."
                : "macOS is getting ready to read \(language.name). Try again in about half a minute.")
        }
        let limit = Duration.seconds(language.hasFastRecognition ? 3 : 40)
        if let lines = await value(within: limit, of: { try? await Reader.recognizeAccurately(image, in: language) }) { return lines }
        states[language] = .failed(at: .now)
        if language.hasFastRecognition { return nil }
        throw TranslationError("macOS can't read \(language.name) now. This can happen when the disk is almost full. Try again.")
    }

    /// Nil when the work takes too long. The recognition cannot be stopped, so this does not wait for its end.
    private func value<T: Sendable>(within limit: Duration, of work: @escaping @Sendable () async -> T?) async -> T? {
        let (answers, answer) = AsyncStream.makeStream(of: T?.self)
        Task { answer.yield(await work()) }
        Task {
            try? await Task.sleep(for: limit)
            answer.yield(nil)
        }
        return await answers.first { _ in true } ?? nil
    }

    /// A picture with the name of the language in the language itself.
    private static func sample(of language: BookLanguage) -> CGImage {
        let context = CGContext(
            data: nil, width: 400, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 60))
        context.textPosition = CGPoint(x: 10, y: 20)
        let font = CTFontCreateWithName("Helvetica" as CFString, 32, nil)
        let text = NSAttributedString(string: language.ownName, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        CTLineDraw(CTLineCreateWithAttributedString(text), context)
        return context.makeImage()!
    }
}

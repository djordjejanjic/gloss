import ImageIO
import Observation
import SwiftUI

/// A picture of the screen, the words marked in it, and their translation.
@MainActor @Observable
final class Reading {
    static let shared = Reading()

    struct Picture {
        let image: CGImage
        /// In points. All places below use this size, measured from the top left.
        let size: CGSize
    }

    private(set) var picture: Picture?
    private(set) var marks: [CGRect] = []
    private(set) var bubble: String?

    private var page: Task<Page, Error>?
    private var preparation: Task<Void, Never>?
    /// The words, once they have been read.
    private var words: Page?
    private var drag: (start: CGPoint, end: CGPoint)?
    private var isTouching = false
    private var passage: Passage?
    private var work: Task<Void, Never>?

    // MARK: The picture

    func open(_ data: Data) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw TranslationError("This picture can't be opened.")
        }
        close()
        let size = CGSize(width: image.width / 3, height: image.height / 3)
        picture = Picture(image: image, size: size)
        preparation = Task { await Settings.shared.translator.prepare() }
        let language = Settings.shared.bookLanguage
        let page = Task { try await Reader.read(image, in: language, size: size) }
        self.page = page
        Task {
            guard let words = try? await page.value, self.page == page else { return }
            self.words = words
            mark()
        }
    }

    func close() {
        clear()
        page?.cancel()
        page = nil
        preparation?.cancel()
        preparation = nil
        words = nil
        picture = nil
    }

    // MARK: Selecting

    func dragged(from start: CGPoint, to end: CGPoint) {
        if !isTouching { clear() }
        isTouching = true
        drag = (start, end)
        mark()
    }

    func lifted(from start: CGPoint, at end: CGPoint) {
        // For a very short tap, this can be the only report of the touch.
        dragged(from: start, to: end)
        isTouching = false
        let settings = Settings.shared
        work = Task {
            let wait = Task {
                try await Task.sleep(for: .milliseconds(350))
                bubble = "…"
            }
            defer { wait.cancel() }
            do {
                // A quick finger can be faster than the reading of the page.
                if words == nil, let page {
                    words = try await page.value
                    try Task.checkCancellation()
                    mark()
                }
                guard let passage, !passage.text.isEmpty else { return clear() }
                let request = TranslationRequest(text: passage.text, context: passage.context, language: settings.language)
                var text = ""
                for try await piece in settings.translator.translate(request) {
                    // A new touch may have put this translation away already.
                    try Task.checkCancellation()
                    text += piece
                    let shown = settings.language.fixingScript(text.trimmingCharacters(in: .whitespacesAndNewlines))
                    guard !shown.isEmpty else { continue }
                    wait.cancel()
                    bubble = shown
                }
                try Task.checkCancellation()
                if text.isEmpty { throw TranslationError("No translation came back.") }
            } catch {
                wait.cancel()
                if !Task.isCancelled { bubble = error.localizedDescription }
            }
        }
    }

    private func clear() {
        work?.cancel()
        work = nil
        drag = nil
        isTouching = false
        passage = nil
        marks = []
        bubble = nil
    }

    /// Marks the words between the ends of the drag.
    private func mark() {
        guard let words, let drag, let height = picture?.size.height else { return }
        // The page measures from the bottom.
        func flip(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: height - p.y) }
        guard let first = words.word(at: flip(drag.start), reach: 14) else { return }
        let passage = words.passage(from: first, to: words.word(near: flip(drag.end), inColumnOf: first))
        self.passage = passage
        marks = passage.marks.map { CGRect(x: $0.minX, y: height - $0.maxY, width: $0.width, height: $0.height) }
    }
}

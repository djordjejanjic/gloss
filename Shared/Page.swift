import CoreGraphics
import Foundation

/// One word read from the screen. Rects use a bottom-left origin, like AppKit views.
struct Word: Equatable, Sendable {
    let text: String
    let rect: CGRect
    /// True when no space comes before this word on its line, as in Japanese.
    var isJoined = false
}

struct Line: Equatable, Sendable {
    let words: [Word]
    var rect: CGRect { words.dropFirst().reduce(words[0].rect) { $0.union($1.rect) } }
}

/// The part of the page the reader marked, with the sentence it came from.
struct Passage: Equatable, Sendable {
    let text: String
    let context: String
    /// One rect for each line, for drawing the highlight.
    let marks: [CGRect]
}

/// The words on screen, in lines, with book-style selection: a drag stays in the column it started in.
struct Page: Sendable {
    struct Position: Equatable, Comparable, Sendable {
        let line: Int
        let word: Int
        static func < (a: Self, b: Self) -> Bool { (a.line, a.word) < (b.line, b.word) }
    }

    /// Top to bottom.
    let lines: [Line]

    init(fragments: [Line]) {
        lines = Self.merge(fragments.filter { !$0.words.isEmpty })
            .sorted { $0.rect.midY > $1.rect.midY }
    }

    /// Joins pieces of one printed line that were recognised separately. Column gaps stay split.
    private static func merge(_ fragments: [Line]) -> [Line] {
        var result: [Line] = []
        for fragment in fragments.sorted(by: { $0.rect.minX < $1.rect.minX }) {
            let r = fragment.rect
            let match = result.firstIndex { line in
                let l = line.rect
                let overlap = min(l.maxY, r.maxY) - max(l.minY, r.minY)
                let gap = r.minX - l.maxX
                return overlap > 0.6 * min(l.height, r.height) && gap > -0.5 * r.height && gap < 1.2 * min(l.height, r.height)
            }
            if let match {
                // From left to right, but Arabic is read from the right.
                let parts = [result[match].words, fragment.words]
                result[match] = Line(words: Array((BookText.isRightToLeft(fragment.words[0].text) ? parts.reversed() : parts).joined()))
            } else {
                result.append(fragment)
            }
        }
        return result
    }

    // MARK: Finding words

    /// The word under a point, or nil when the point is on empty paper. A finger needs a larger reach than a pointer.
    func word(at point: CGPoint, reach: CGFloat = 0) -> Position? {
        guard let hit = nearest(to: point, in: Array(lines.indices)) else { return nil }
        let r = lines[hit.line].words[hit.word].rect
        let margin = max(reach, 0.35 * r.height)
        return r.insetBy(dx: -margin, dy: -margin).contains(point) ? hit : nil
    }

    /// The word a drag has reached. It never leaves the column of the word it started on.
    func word(near point: CGPoint, inColumnOf anchor: Position) -> Position {
        nearest(to: point, in: column(of: anchor.line)) ?? anchor
    }

    private func nearest(to point: CGPoint, in candidates: [Int]) -> Position? {
        let line = candidates.min { distance(point, lines[$0].rect) < distance(point, lines[$1].rect) }
        guard let line else { return nil }
        let words = lines[line].words
        let word = words.indices.min {
            horizontalDistance(point.x, words[$0].rect) < horizontalDistance(point.x, words[$1].rect)
        }!
        return Position(line: line, word: word)
    }

    private func column(of line: Int) -> [Int] {
        let anchor = lines[line].rect
        return lines.indices.filter {
            let r = lines[$0].rect
            return min(r.maxX, anchor.maxX) - max(r.minX, anchor.minX) > 0.5 * min(r.width, anchor.width)
        }
    }

    // MARK: Selecting

    func passage(from a: Position, to b: Position) -> Passage {
        let column = column(of: a.line)
        var (start, end) = (min(a, b), max(a, b))

        // A word broken over two lines ("cur-" / "rent") is always taken whole.
        if start.word == 0, let i = column.firstIndex(of: start.line), i > 0, isBroken(column[i - 1], before: start.line) {
            start = Position(line: column[i - 1], word: lines[column[i - 1]].words.count - 1)
        }
        if end.word == lines[end.line].words.count - 1, let i = column.firstIndex(of: end.line),
           i + 1 < column.count, isBroken(end.line, before: column[i + 1]) {
            end = Position(line: column[i + 1], word: 0)
        }

        var builder = TextBuilder()
        var marks: [CGRect] = []
        for line in paragraph(around: start.line, through: end.line, in: column) {
            var marked: CGRect?
            for (i, word) in lines[line].words.enumerated() {
                let position = Position(line: line, word: i)
                let isMarked = position >= start && position <= end
                builder.add(word, marked: isMarked, startsLine: i == 0)
                if isMarked { marked = marked?.union(word.rect) ?? word.rect }
            }
            if let marked { marks.append(marked) }
        }
        return Passage(text: BookText.trim(builder.markedText), context: builder.sentences, marks: marks)
    }

    private func isBroken(_ line: Int, before next: Int) -> Bool {
        guard let last = lines[line].words.last?.text, last.count > 1, last.hasSuffix("-"),
              let first = lines[next].words.first?.text.first, first.isLowercase else { return false }
        return lines[line].rect.minY - lines[next].rect.maxY < 1.5 * lines[line].rect.height
    }

    /// The marked lines plus the lines around them, up to the nearest larger gap (a heading, figure or formula).
    private func paragraph(around first: Int, through last: Int, in column: [Int]) -> [Int] {
        guard var low = column.firstIndex(of: first), var high = column.firstIndex(of: last) else { return [] }
        func touching(_ upper: Int, _ lower: Int) -> Bool {
            let (u, l) = (lines[column[upper]].rect, lines[column[lower]].rect)
            return u.minY - l.maxY < 1.2 * min(u.height, l.height)
        }
        let limit = 6
        let (startLow, startHigh) = (low, high)
        while low > 0, startLow - low < limit, touching(low - 1, low) { low -= 1 }
        while high + 1 < column.count, high - startHigh < limit, touching(high, high + 1) { high += 1 }
        return Array(column[low...high])
    }
}

/// Builds running text from words and remembers which part is marked.
private struct TextBuilder {
    private var text = ""
    private var start: String.Index?
    private var end: String.Index?

    var markedText: String {
        guard let start, let end else { return "" }
        return String(text[start..<end])
    }

    /// The full sentences that the marked part touches.
    var sentences: String {
        guard let start, let end else { return "" }
        return BookText.sentences(in: text, touching: start..<end)
    }

    mutating func add(_ word: Word, marked: Bool, startsLine: Bool) {
        // Offsets, because changing the string invalidates its indices.
        var startOffset = start.map { text.distance(from: text.startIndex, to: $0) }
        var endOffset = end.map { text.distance(from: text.startIndex, to: $0) }

        if startsLine, text.count > 1, text.hasSuffix("-"), word.text.first?.isLowercase == true {
            text.removeLast()
        } else if let last = text.last, let next = word.text.first, !word.isJoined,
                  !(startsLine && BookText.isUnspaced(last) && BookText.isUnspaced(next)) {
            text += " "
        }
        let wordOffset = text.count
        text += word.text
        if marked {
            startOffset = startOffset ?? wordOffset
            endOffset = text.count
        }
        start = startOffset.map { text.index(text.startIndex, offsetBy: $0) }
        end = endOffset.map { text.index(text.startIndex, offsetBy: min($0, text.count)) }
    }
}

private func horizontalDistance(_ x: CGFloat, _ r: CGRect) -> CGFloat { max(r.minX - x, 0, x - r.maxX) }

/// Rows matter more than columns: a drag slightly past the end of a line should stay on that line.
private func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
    3 * max(r.minY - p.y, 0, p.y - r.maxY) + horizontalDistance(p.x, r)
}

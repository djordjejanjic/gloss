import Foundation
import NaturalLanguage

/// Tidies text taken from books.
enum BookText {
    /// Joins words broken over two lines, and removes invisible characters and line breaks.
    static func clean(_ text: String) -> String {
        text.replacing("\u{AD}", with: "").replacing("\u{FFFC}", with: "")
            .replacing(/(\p{L})-[ \t]*[\r\n]+\s*(\p{Ll})/) { "\($0.output.1)\($0.output.2)" }
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Drops punctuation picked up at the edges of a few words. Longer passages keep theirs.
    static func trim(_ text: String) -> String {
        guard text.split(separator: " ").count <= 4 else { return text }
        return text.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()[]{}\"'“”‘’«»—– "))
    }

    /// The full sentences that a part of the text touches.
    static func sentences(in text: String, touching part: Range<String.Index>) -> String {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        let ranges = tokenizer.tokens(for: text.startIndex..<text.endIndex)
            .filter { $0.lowerBound < part.upperBound && $0.upperBound > part.lowerBound }
        guard let first = ranges.first, let last = ranges.last else { return text }
        return text[first.lowerBound..<last.upperBound].trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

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
        guard text.split(separator: " ").count <= 4, text.count <= 12 || !text.contains(where: isUnspaced) else { return text }
        return text.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()[]{}\"'“”‘’«»—– 。、，；：！？「」『』（）《》"))
    }

    /// True for the characters of Japanese, Chinese and Thai, which put no spaces between words.
    static func isUnspaced(_ character: Character) -> Bool {
        switch character.unicodeScalars.first!.value {
        case 0x0E00...0x0E7F, 0x3000...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF00...0xFFEF, 0x20000...0x323AF: true
        default: false
        }
    }

    static func isRightToLeft(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0590...0x08FF).contains($0.value) || (0xFB1D...0xFEFC).contains($0.value) }
    }

    /// The words in text that has no spaces in it. Punctuation stays with the word before it.
    static func words(in text: Substring) -> [Range<String.Index>] {
        guard text.contains(where: isUnspaced) else { return [text.startIndex..<text.endIndex] }
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = String(text)
        let copy = tokenizer.string!
        let starts = tokenizer.tokens(for: copy.startIndex..<copy.endIndex).dropFirst()
            .map { text.index(text.startIndex, offsetBy: copy.distance(from: copy.startIndex, to: $0.lowerBound)) }
        return zip([text.startIndex] + starts, starts + [text.endIndex]).map { $0..<$1 }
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

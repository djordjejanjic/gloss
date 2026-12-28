import Foundation

struct Language: Hashable, Identifiable, Sendable {
    let id: String
    /// The name used in Settings.
    let name: String
    /// The name used in prompts.
    let promptName: String

    static let all: [Language] = [
        .init(id: "sr-Latn", name: "Serbian (Latin)", promptName: "Serbian"),
        .init(id: "sr-Cyrl", name: "Serbian (Cyrillic)", promptName: "Serbian"),
    ] + [
        ("ar", "Arabic"), ("bg", "Bulgarian"), ("zh", "Chinese"), ("hr", "Croatian"), ("cs", "Czech"),
        ("da", "Danish"), ("nl", "Dutch"), ("en", "English"), ("fi", "Finnish"), ("fr", "French"),
        ("de", "German"), ("el", "Greek"), ("he", "Hebrew"), ("hi", "Hindi"), ("hu", "Hungarian"),
        ("it", "Italian"), ("ja", "Japanese"), ("ko", "Korean"), ("no", "Norwegian"), ("pl", "Polish"),
        ("pt", "Portuguese"), ("ro", "Romanian"), ("ru", "Russian"), ("sk", "Slovak"), ("sl", "Slovenian"),
        ("es", "Spanish"), ("sv", "Swedish"), ("tr", "Turkish"), ("uk", "Ukrainian"), ("vi", "Vietnamese"),
    ].map { Language(id: $0.0, name: $0.1, promptName: $0.1) }

    static func with(id: String) -> Language { all.first { $0.id == id } ?? all[0] }

    /// Models mix up the two Serbian scripts, so the script is fixed here and not left to the prompt.
    func fixingScript(_ text: String) -> String {
        switch id {
        case "sr-Latn": SerbianScript.latin(text)
        case "sr-Cyrl": SerbianScript.cyrillic(text)
        default: text
        }
    }
}

enum SerbianScript {
    private static let pairs: [(Character, String)] = [
        ("а", "a"), ("б", "b"), ("в", "v"), ("г", "g"), ("д", "d"), ("ђ", "đ"), ("е", "e"), ("ж", "ž"),
        ("з", "z"), ("и", "i"), ("ј", "j"), ("к", "k"), ("л", "l"), ("љ", "lj"), ("м", "m"), ("н", "n"),
        ("њ", "nj"), ("о", "o"), ("п", "p"), ("р", "r"), ("с", "s"), ("т", "t"), ("ћ", "ć"), ("у", "u"),
        ("ф", "f"), ("х", "h"), ("ц", "c"), ("ч", "č"), ("џ", "dž"), ("ш", "š"),
    ]
    private static let toLatin = Dictionary(uniqueKeysWithValues: pairs)
    private static let toCyrillic = Dictionary(uniqueKeysWithValues: pairs.map { ($1, $0) })

    static func latin(_ text: String) -> String {
        let characters = Array(text)
        var result = ""
        for (i, character) in characters.enumerated() {
            let lower = Character(character.lowercased())
            guard let latin = toLatin[lower] else { result.append(character); continue }
            if character == lower {
                result += latin
            } else {
                // "Љубав" becomes "Ljubav", but "ЉУБАВ" becomes "LJUBAV".
                let next = i + 1 < characters.count ? characters[i + 1] : nil
                let previous = i > 0 ? characters[i - 1] : nil
                let allCaps = next?.isLetter == true ? next!.isUppercase : previous?.isUppercase == true
                result += allCaps ? latin.uppercased() : latin.prefix(1).uppercased() + latin.dropFirst()
            }
        }
        return result
    }

    static func cyrillic(_ text: String) -> String {
        let characters = Array(text)
        var result = ""
        var i = 0
        while i < characters.count {
            let pair = i + 1 < characters.count ? String(characters[i...i + 1]) : ""
            let match = toCyrillic[pair.lowercased()].map { ($0, 2) }
                ?? toCyrillic[characters[i].lowercased()].map { ($0, 1) }
            guard let (letter, length) = match else { result.append(characters[i]); i += 1; continue }
            result += characters[i].isUppercase ? letter.uppercased() : String(letter)
            i += length
        }
        return result
    }
}

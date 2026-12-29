import Foundation

/// A language that Gloss can read from a picture. When an app gives the selected text itself, the language does not matter.
struct BookLanguage: Hashable, Identifiable, Sendable {
    /// The name of the language in Vision.
    let id: String
    let name: String

    static let all: [BookLanguage] = [
        ("ar-SA", "Arabic"), ("zh-Hans", "Chinese (Simplified)"), ("zh-Hant", "Chinese (Traditional)"), ("cs-CZ", "Czech"),
        ("da-DK", "Danish"), ("nl-NL", "Dutch"), ("en-US", "English"), ("fi-FI", "Finnish"), ("fr-FR", "French"),
        ("de-DE", "German"), ("hi-IN", "Hindi"), ("id-ID", "Indonesian"), ("it-IT", "Italian"), ("ja-JP", "Japanese"),
        ("ko-KR", "Korean"), ("ms-MY", "Malay"), ("mr-IN", "Marathi"), ("nb-NO", "Norwegian"), ("pl-PL", "Polish"),
        ("pt-BR", "Portuguese"), ("ro-RO", "Romanian"), ("ru-RU", "Russian"), ("es-ES", "Spanish"), ("sv-SE", "Swedish"),
        ("th-TH", "Thai"), ("tr-TR", "Turkish"), ("uk-UA", "Ukrainian"), ("vi-VT", "Vietnamese"),
    ].map { BookLanguage(id: $0.0, name: $0.1) }

    static let english = with(id: "en-US")

    static func with(id: String) -> BookLanguage { all.first { $0.id == id } ?? all.first { $0.id == "en-US" }! }

    /// The languages of the fast recognition.
    private static let fast = ["en-US", "de-DE", "fr-FR", "it-IT", "es-ES", "pt-BR"]

    var hasFastRecognition: Bool { Self.fast.contains(id) }

    /// What to ask the recognition for. The first language counts most. The others help with quotations and names.
    var recognized: [String] { [id] + (hasFastRecognition ? Self.fast : ["en-US"]).filter { $0 != id } }

    /// The name of the language in the language itself, for example "Русский".
    var ownName: String { Locale(identifier: id).localizedString(forLanguageCode: id) ?? name }
}

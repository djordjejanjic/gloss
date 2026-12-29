import Foundation
import Observation

enum Engine: String, CaseIterable, Identifiable {
    case local, claude, openAI
    var id: Self { self }
    var name: String {
        switch self {
        #if os(macOS)
        case .local: "On this Mac"
        #else
        case .local: "On this iPhone"
        #endif
        case .claude: "Claude"
        case .openAI: "OpenAI-compatible"
        }
    }
}

@MainActor @Observable
final class Settings {
    static let shared = Settings()

    var languageID: String { didSet { save(languageID, "language") } }
    var bookLanguageID: String {
        didSet {
            save(bookLanguageID, "bookLanguage")
            let language = bookLanguage
            Task.detached(priority: .utility) { await Reader.prepare(for: language) }
        }
    }
    var theme: Theme { didSet { save(theme.rawValue, "theme") } }
    var engine: Engine { didSet { save(engine.rawValue, "engine") } }
    var claudeModel: String { didSet { save(claudeModel, "claudeModel") } }
    var openAIAddress: String { didSet { save(openAIAddress, "openAIAddress") } }
    var openAIModel: String { didSet { save(openAIModel, "openAIModel") } }
    var claudeKey: String { didSet { Keychain.set(claudeKey, for: "claude") } }
    var openAIKey: String { didSet { Keychain.set(openAIKey, for: "openai") } }

    #if os(macOS)
    var holdKey: HoldKey { didSet { save(holdKey.rawValue, "holdKey") } }
    var localModel: String { didSet { save(localModel, "localModel") } }
    #endif

    var language: Language { .with(id: languageID) }
    var bookLanguage: BookLanguage { .with(id: bookLanguageID) }

    var translator: any Translator {
        switch engine {
        #if os(macOS)
        case .local: OllamaTranslator(model: localModel)
        #else
        case .local: PhoneTranslator()
        #endif
        case .claude: ClaudeTranslator(key: claudeKey, model: claudeModel)
        case .openAI: OpenAITranslator(address: openAIAddress, key: openAIKey, model: openAIModel)
        }
    }

    private init() {
        let d = UserDefaults.standard
        languageID = d.string(forKey: "language") ?? "sr-Latn"
        bookLanguageID = d.string(forKey: "bookLanguage") ?? BookLanguage.english.id
        theme = d.string(forKey: "theme").flatMap(Theme.init) ?? .dark
        #if os(macOS)
        engine = d.string(forKey: "engine").flatMap(Engine.init) ?? .local
        holdKey = d.string(forKey: "holdKey").flatMap(HoldKey.init) ?? .option
        localModel = d.string(forKey: "localModel") ?? LocalModel.best.id
        #else
        engine = d.string(forKey: "engine").flatMap(Engine.init) ?? (ModelFile.fits ? .local : .claude)
        #endif
        claudeModel = d.string(forKey: "claudeModel") ?? ClaudeTranslator.models[0].id
        openAIAddress = d.string(forKey: "openAIAddress") ?? "https://api.openai.com/v1"
        openAIModel = d.string(forKey: "openAIModel") ?? ""
        claudeKey = Keychain.get("claude")
        openAIKey = Keychain.get("openai")
    }

    /// Translates one word in a sentence and says how long it took, or what went wrong.
    func trial() async -> String {
        let request = TranslationRequest(text: "current", context: "The current flows through copper.", language: language)
        do {
            #if os(macOS)
            if engine == .local { try await Ollama.start() }
            #endif
            let start = ContinuousClock.now
            var text = ""
            for try await piece in translator.translate(request) { text += piece }
            let seconds = (ContinuousClock.now - start) / .seconds(1)
            let shown = language.fixingScript(text.trimmingCharacters(in: .whitespacesAndNewlines))
            return "\(shown)  (\(seconds.formatted(.number.precision(.fractionLength(1)))) s)"
        } catch {
            return error.localizedDescription
        }
    }

    private func save(_ value: String, _ key: String) { UserDefaults.standard.set(value, forKey: key) }
}

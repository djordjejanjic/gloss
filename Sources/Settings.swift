import Carbon.HIToolbox
import Foundation
import Security
import SwiftUI

enum Engine: String, CaseIterable, Identifiable {
    case local, claude, openAI
    var id: Self { self }
    var name: String {
        switch self {
        case .local: "On this Mac"
        case .claude: "Claude"
        case .openAI: "OpenAI-compatible"
        }
    }
}

enum HoldKey: String, CaseIterable, Identifiable {
    case option, rightOption, globe
    var id: Self { self }
    var name: String {
        switch self {
        case .option: "Option ⌥"
        case .rightOption: "Right Option ⌥"
        case .globe: "Globe / Fn"
        }
    }

    /// Whether this key is down right now, with no other modifier. Reading the state needs no permission.
    var isHeld: Bool {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        guard flags.isDisjoint(with: [.maskCommand, .maskControl, .maskShift]) else { return false }
        switch self {
        case .option: return flags.contains(.maskAlternate)
        case .rightOption: return CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_RightOption))
        case .globe: return flags.contains(.maskSecondaryFn) && !flags.contains(.maskAlternate)
        }
    }
}

@MainActor @Observable
final class Settings {
    static let shared = Settings()

    var languageID: String { didSet { save(languageID, "language") } }
    var holdKey: HoldKey { didSet { save(holdKey.rawValue, "holdKey") } }
    var theme: Theme { didSet { save(theme.rawValue, "theme") } }
    var engine: Engine { didSet { save(engine.rawValue, "engine") } }
    var localModel: String { didSet { save(localModel, "localModel") } }
    var claudeModel: String { didSet { save(claudeModel, "claudeModel") } }
    var openAIAddress: String { didSet { save(openAIAddress, "openAIAddress") } }
    var openAIModel: String { didSet { save(openAIModel, "openAIModel") } }
    var claudeKey: String { didSet { Keychain.set(claudeKey, for: "claude") } }
    var openAIKey: String { didSet { Keychain.set(openAIKey, for: "openai") } }

    var language: Language { .with(id: languageID) }

    var translator: any Translator {
        switch engine {
        case .local: OllamaTranslator(model: localModel)
        case .claude: ClaudeTranslator(key: claudeKey, model: claudeModel)
        case .openAI: OpenAITranslator(address: openAIAddress, key: openAIKey, model: openAIModel)
        }
    }

    private init() {
        let d = UserDefaults.standard
        languageID = d.string(forKey: "language") ?? "sr-Latn"
        holdKey = d.string(forKey: "holdKey").flatMap(HoldKey.init) ?? .option
        theme = d.string(forKey: "theme").flatMap(Theme.init) ?? .dark
        engine = d.string(forKey: "engine").flatMap(Engine.init) ?? .local
        localModel = d.string(forKey: "localModel") ?? LocalModel.best.id
        claudeModel = d.string(forKey: "claudeModel") ?? ClaudeTranslator.models[0].id
        openAIAddress = d.string(forKey: "openAIAddress") ?? "https://api.openai.com/v1"
        openAIModel = d.string(forKey: "openAIModel") ?? ""
        claudeKey = Keychain.get("claude")
        openAIKey = Keychain.get("openai")
    }

    private func save(_ value: String, _ key: String) { UserDefaults.standard.set(value, forKey: key) }
}

enum Keychain {
    private static func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.sysi.gloss", kSecAttrAccount: account]
    }

    static func get(_ account: String) -> String {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query(account).merging([kSecReturnData: true]) { $1 } as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func set(_ value: String, for account: String) {
        SecItemDelete(query(account) as CFDictionary)
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        SecItemAdd(query(account).merging([kSecValueData: Data(value.utf8)]) { $1 } as CFDictionary, nil)
    }
}

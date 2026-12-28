import AppIntents

/// The step that a shortcut runs after "Take Screenshot".
struct TranslateFromPicture: AppIntent {
    static let title: LocalizedStringResource = "Translate from Picture"
    static let description = IntentDescription("Opens a picture in Gloss. Drag across words in it to translate them.")
    /// Starts in the background, so that Gloss already shows the picture when it comes to the front.
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

    @Parameter(title: "Picture", supportedContentTypes: [.image], inputConnectionBehavior: .connectToPreviousIntentResult)
    var picture: IntentFile

    static var parameterSummary: some ParameterSummary { Summary("Translate words in \(\.$picture)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        try Reading.shared.open(picture.data)
        try await continueInForeground(alwaysConfirm: false)
        return .result()
    }
}

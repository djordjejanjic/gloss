import SwiftUI

struct PhoneSettingsView: View {
    @Bindable private var settings = Settings.shared
    @State private var trial: String?
    @State private var isTrying = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    step(1, "Make a new shortcut. If you see “Describe a shortcut”, tap **Edit**.")
                    step(2, "Add the action **Take Screenshot**.")
                    step(3, "Add the action **Translate from Picture** from Gloss.")
                    Button("Open Shortcuts") { openURL(URL(string: "shortcuts://create-shortcut")!) }
                } header: {
                    Text("Set up once")
                } footer: {
                    Text("""
                    Then choose how to start it. For the Action button: Settings, Action Button, Shortcut. \
                    For a double tap on the back of the iPhone: Settings, Accessibility, Touch, Back Tap.

                    To go back to your book, swipe right along the bottom edge of the screen.
                    """)
                }
                Section {
                    Picker("Translate into", selection: $settings.languageID) {
                        ForEach(Language.all) { Text($0.name).tag($0.id) }
                    }
                    HStack {
                        Text("Bubble")
                        Spacer()
                        ThemePicker(theme: $settings.theme)
                    }
                }
                Section {
                    Picker("Translate with", selection: $settings.engine) {
                        ForEach(Engine.allCases) { Text($0.name).tag($0) }
                    }
                    switch settings.engine {
                    case .claude:
                        SecureField("API key", text: $settings.claudeKey, prompt: Text("API key, sk-ant-…"))
                        Picker("Model", selection: $settings.claudeModel) {
                            ForEach(ClaudeTranslator.models, id: \.id) { Text($0.name).tag($0.id) }
                        }
                    case .openAI:
                        TextField("Address", text: $settings.openAIAddress)
                            .keyboardType(.URL)
                        SecureField("API key", text: $settings.openAIKey, prompt: Text("API key"))
                        TextField("Model", text: $settings.openAIModel, prompt: Text("Model"))
                    }
                    Button("Try it") {
                        isTrying = true
                        trial = "…"
                        Task {
                            trial = await settings.trial()
                            isTrying = false
                        }
                    }
                    .disabled(isTrying)
                    Text(trial ?? "“current” in “The current flows through copper.”")
                        .foregroundStyle(trial == nil ? .secondary : .primary)
                } footer: {
                    Text("""
                    The words you select and the sentence around them are sent to this service. \
                    The picture stays on your iPhone. Your key is kept in the Keychain.
                    """)
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            }
            .navigationTitle("Gloss")
            .onChange(of: settings.engine) { trial = nil }
        }
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        LabeledContent { } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(number, format: .number).foregroundStyle(.secondary).monospacedDigit()
                Text(text)
            }
        }
    }
}

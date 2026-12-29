import SwiftUI

struct PhoneSettingsView: View {
    @Bindable private var settings = Settings.shared
    private let model = ModelFile.shared
    @State private var trial: String?
    @State private var isTrying = false
    @State private var isRemoving = false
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
                    Picker("Book language", selection: $settings.bookLanguageID) {
                        ForEach(BookLanguage.all) { Text($0.name).tag($0.id) }
                    }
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
                    case .local:
                        if ModelFile.fits { modelRow } else { Text("This iPhone has too little memory for a good model.") }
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
                    .disabled(isTrying || settings.engine == .local && model.state != .ready)
                    Text(trial ?? "“current” in “The current flows through copper.”")
                        .foregroundStyle(trial == nil ? .secondary : .primary)
                } footer: {
                    if settings.engine == .local {
                        Text("The words you select and the picture stay on your iPhone.")
                    } else {
                        Text("""
                        The words you select and the sentence around them are sent to this service. \
                        The picture stays on your iPhone. Your key is kept in the Keychain.
                        """)
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            }
            .navigationTitle("Gloss")
            .onChange(of: settings.engine) { trial = nil }
        }
    }

    @ViewBuilder private var modelRow: some View {
        let size = ModelFile.bytes.formatted(.byteCount(style: .file))
        switch model.state {
        case .missing:
            VStack(alignment: .leading, spacing: 4) {
                Text(ModelFile.name)
                Text(model.problem ?? "Free, and works without a network. \(size) download over Wi-Fi.")
                    .font(.footnote)
                    .foregroundStyle(model.problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
            }
            Button(model.isPartlyHere ? "Continue the download" : "Download") { model.download() }
        case .downloading(let bytes):
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: min(Double(bytes) / Double(ModelFile.bytes), 1))
                Text(model.isNetworkMetered
                    ? "Waiting for Wi-Fi. This network is a hotspot or mobile data, and the model is \(size)."
                    : "\(bytes.formatted(.byteCount(style: .file, spellsOutZero: false))) of \(size). You can use other apps while it downloads.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Button("Pause") { Task { await model.pause() } }
        case .checking:
            LabeledContent("Checking the download…") { ProgressView() }
        case .ready:
            HStack {
                Text(ModelFile.name)
                Spacer()
                Button("Remove", role: .destructive) { isRemoving = true }
                    // Without this, a tap anywhere in the row counts.
                    .buttonStyle(.borderless)
                    .confirmationDialog("Remove the model from this iPhone?", isPresented: $isRemoving, titleVisibility: .visible) {
                        Button("Remove", role: .destructive) {
                            Task {
                                await PhoneTranslator.rest()
                                model.remove()
                            }
                        }
                    } message: {
                        Text("To use it again, you must download \(size).")
                    }
            }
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

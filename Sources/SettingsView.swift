import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var settings = Settings.shared
    @State private var canSelect = SelectedText.isAllowed
    @State private var canRead = CGPreflightScreenCaptureAccess()
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var trial: String?
    @State private var isTrying = false

    var body: some View {
        Form {
            if !canSelect || !canRead {
                Section("Permissions") {
                    if !canSelect {
                        permission("Accessibility", "Needed to see the text you select.") { SelectedText.askPermission() }
                    }
                    if !canRead {
                        permission("Screen Recording", "Recommended. Books and other apps don't always share the selected text. Gloss then reads it from the screen.") {
                            CGRequestScreenCaptureAccess()
                        }
                    }
                }
            }
            Section {
                Picker("Translate into", selection: $settings.languageID) {
                    ForEach(Language.all) { Text($0.name).tag($0.id) }
                }
                Picker("Hold while selecting", selection: $settings.holdKey) {
                    ForEach(HoldKey.allCases) { Text($0.name).tag($0) }
                }
                HStack {
                    Text("Bubble")
                    Spacer()
                    ThemePicker(theme: $settings.theme)
                }
                Toggle("Open at login", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                        opensAtLogin = SMAppService.mainApp.status == .enabled
                    }
            }
            Section {
                Picker("Translate with", selection: $settings.engine) {
                    ForEach(Engine.allCases) { Text($0.name).tag($0) }
                }
                switch settings.engine {
                case .local:
                    LocalModelRows(settings: settings)
                case .claude:
                    SecureField("API key", text: $settings.claudeKey, prompt: Text("sk-ant-…"))
                    Picker("Model", selection: $settings.claudeModel) {
                        ForEach(ClaudeTranslator.models, id: \.id) { Text($0.name).tag($0.id) }
                    }
                case .openAI:
                    TextField("Address", text: $settings.openAIAddress)
                    SecureField("API key", text: $settings.openAIKey)
                    TextField("Model", text: $settings.openAIModel)
                }
                LabeledContent {
                    Button("Try it", action: tryIt).disabled(isTrying)
                } label: {
                    Text(trial ?? "“current” in “The current flows through copper.”")
                        .foregroundStyle(trial == nil ? .secondary : .primary)
                }
            } footer: {
                Text(settings.engine == .local
                    ? "Everything stays on this Mac."
                    : "The words you select and the sentence around them are sent to this service. Your key is kept in the Keychain.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            canSelect = SelectedText.isAllowed
            canRead = CGPreflightScreenCaptureAccess()
        }
        .onChange(of: settings.engine) { trial = nil }
    }

    private func permission(_ name: String, _ reason: String, ask: @escaping () -> Void) -> some View {
        LabeledContent {
            Button("Allow…", action: ask)
        } label: {
            Text(name)
            Text(reason)
        }
    }

    private func tryIt() {
        isTrying = true
        trial = "…"
        let request = TranslationRequest(
            text: "current", context: "The current flows through copper.", language: settings.language)
        let translator = settings.translator
        Task {
            defer { isTrying = false }
            do {
                if translator is OllamaTranslator { try await Ollama.start() }
                let start = ContinuousClock.now
                var text = ""
                for try await piece in translator.translate(request) { text += piece }
                let seconds = (ContinuousClock.now - start) / .seconds(1)
                let shown = settings.language.fixingScript(text.trimmingCharacters(in: .whitespacesAndNewlines))
                trial = "\(shown)  (\(seconds.formatted(.number.precision(.fractionLength(1)))) s)"
            } catch {
                trial = error.localizedDescription
            }
        }
    }
}

/// Six small bubbles, each in its own colours.
private struct ThemePicker: View {
    @Binding var theme: Theme

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Theme.allCases) { option in
                let shape = RoundedRectangle(cornerRadius: 4)
                Button { theme = option } label: {
                    Text("Aa")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(nsColor: NSColor(option.text)))
                        .frame(width: 32, height: 22)
                        .background(Color(nsColor: NSColor(option.background)), in: shape)
                        .overlay(shape.strokeBorder(.primary.opacity(0.2), lineWidth: 0.5))
                        .padding(3)
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(option == theme ? Color.accentColor : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .help(option.name)
                .accessibilityLabel(option.name)
                .accessibilityAddTraits(option == theme ? .isSelected : [])
            }
        }
    }
}

private struct LocalModelRows: View {
    @Bindable var settings: Settings
    @State private var hasOllama = Ollama.isInstalled
    /// Nil until Ollama has answered.
    @State private var installed: [String]?
    @State private var progress: Double?
    @State private var problem: String?

    private var offered: LocalModel? { LocalModel.all.first { $0.id == settings.localModel } }
    /// Gloss's own models first, then whatever else Ollama has.
    private var others: [String] {
        Set((installed ?? []) + [settings.localModel]).subtracting(LocalModel.all.map(\.id)).sorted()
    }

    var body: some View {
        if !hasOllama {
            LabeledContent {
                Button("Get Ollama") { NSWorkspace.shared.open(Ollama.download) }
            } label: {
                Text("Ollama is not installed")
                Text("Gloss uses this free app to run models on your Mac. Install it and open it once.")
            }
        }
        Picker(selection: $settings.localModel) {
            ForEach(LocalModel.all) { Text($0.title).tag($0.id) }
            if !others.isEmpty {
                Divider()
                ForEach(others, id: \.self) { Text($0).tag($0) }
            }
        } label: {
            Text("Model")
            Text(offered?.note ?? "Not tested with Gloss. We recommend Hy-MT3 7B.")
        }
        .disabled(progress != nil)
        .task {
            // Keeps looking, so the window updates by itself when Ollama arrives.
            while !Task.isCancelled {
                await refresh()
                if installed != nil { break }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        if let progress {
            ProgressView("Downloading…", value: progress)
        } else if let offered, let installed, !installed.contains(offered.id) {
            LabeledContent {
                Button("Download") { download(offered) }
            } label: {
                Text("This model is not on your Mac yet")
                if let problem { Text(problem) }
            }
        } else if hasOllama, let problem {
            Text(problem).foregroundStyle(.secondary)
        }
    }

    private func refresh() async {
        hasOllama = Ollama.isInstalled
        do {
            try await Ollama.start()
            installed = try await Ollama.installedModels()
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    private func download(_ model: LocalModel) {
        progress = 0
        problem = nil
        Task {
            do {
                try await Ollama.install(model) { value in Task { @MainActor in progress = value } }
                progress = nil
                await refresh()
            } catch {
                progress = nil
                problem = error.localizedDescription
            }
        }
    }
}

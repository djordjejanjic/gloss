import AppKit

/// The models Gloss offers to download. Any other model in Ollama can be chosen too.
struct LocalModel: Identifiable, Sendable {
    /// The name in Ollama.
    let id: String
    /// Where the weights come from.
    let source: String
    let title: String
    let note: String
    /// Replaces the chat template and stop words that Ollama reads from the model file.
    var overrides: [String: any Sendable] = [:]

    static let best = LocalModel(
        id: "hy-mt3-7b", source: "hf.co/tencent/Hy-MT3-7B-GGUF:Q4_K_M",
        title: "Hy-MT3 7B (recommended)", note: "The best translations in our tests. 5.1 GB download, about 6 GB of memory while in use.")

    static let light = LocalModel(
        id: "hy-mt3", source: "hf.co/tencent/Hy-MT3-1.8B-GGUF:Q8_0",
        title: "Hy-MT3 1.8B", note: "Lighter and faster, but often wrong on single words. 1.9 GB download, about 2 GB of memory.",
        // Ollama garbles this model's template, so this is the published one.
        overrides: [
            "template": "{{- range .Messages }}{{- if eq .Role \"user\" }}<｜hy_User｜>{{ .Content }}"
                + "{{- else if eq .Role \"assistant\" }}<｜hy_Assistant｜>{{ .Content }}<｜hy_place▁holder▁no▁2｜>"
                + "{{- end }}{{- end }}<｜hy_Assistant｜>",
            "parameters": [
                "stop": ["<｜hy_place▁holder▁no▁2｜>", "<｜hy_place▁holder▁no▁8｜>"], "repeat_penalty": 1.05,
            ] as [String: any Sendable],
        ])

    static let all = [best, light]
}

struct OllamaTranslator: Translator {
    /// The same for loading and translating. Ollama loads the model again when they differ.
    private static let options: [String: any Sendable] = ["temperature": 0, "num_ctx": 4096]

    let model: String

    func prepare() async {
        _ = try? await Ollama.send("api/generate", ["model": model, "keep_alive": "5m", "options": Self.options])
    }

    func translate(_ request: TranslationRequest) -> AsyncThrowingStream<String, Error> {
        let body: [String: Any] = [
            "model": model, "messages": Prompt.messages(for: model, request), "stream": true, "think": false, "keep_alive": "5m",
            "options": Self.options,
        ]
        let name = LocalModel.all.first { $0.id == model }?.title ?? model
        return stream(Ollama.request("api/chat", body), notFound: "\(name) is not on this Mac yet. Download it in Gloss's settings.") { line in
            guard let json = json(line) else { return nil }
            if let error = json["error"] as? String { throw TranslationError(error) }
            return (json["message"] as? [String: Any])?["content"] as? String
        }
    }
}

/// The small part of Ollama's local API that Gloss needs.
enum Ollama {
    static let address = URL(string: "http://127.0.0.1:11434")!

    static func request(_ path: String, _ body: [String: Any]? = nil, method: String = "POST") -> URLRequest {
        var request = URLRequest(url: address.appending(path: path), timeoutInterval: 60)
        if let body {
            request.httpMethod = method
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    @discardableResult
    static func send(_ path: String, _ body: [String: Any]? = nil, method: String = "POST") async throws -> [String: Any] {
        let (data, response) = try await URLSession.shared.data(for: request(path, body, method: method))
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw TranslationError(json["error"] as? String ?? "Ollama returned an error.")
        }
        return json
    }

    static let download = URL(string: "https://ollama.com/download/mac")!

    @MainActor private static var app: URL? {
        #if DEBUG
        if pretendsToBeMissing { return nil }
        #endif
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.electron.ollama")
    }

    /// Ollama comes as an app, or as a command from Homebrew.
    @MainActor static var isInstalled: Bool {
        #if DEBUG
        if pretendsToBeMissing { return false }
        #endif
        return app != nil || ["/opt/homebrew/bin/ollama", "/usr/local/bin/ollama"].contains(where: FileManager.default.isExecutableFile)
    }

    #if DEBUG
    /// Launch with `-noOllama YES` to see what a new user sees.
    static var pretendsToBeMissing: Bool { UserDefaults.standard.bool(forKey: "noOllama") }
    #endif

    /// Opens Ollama in the background if it is installed but not running.
    @MainActor
    static func start() async throws {
        guard isInstalled else { throw TranslationError("Ollama is not installed. Open Gloss's settings to get it.") }
        if (try? await send("api/version")) != nil { return }
        guard let app else { throw TranslationError("Ollama is not running. In Terminal, run: ollama serve") }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = false
        options.hides = true
        _ = try await NSWorkspace.shared.openApplication(at: app, configuration: options)
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(250))
            if (try? await send("api/version")) != nil { return }
        }
        throw TranslationError("Ollama did not start.")
    }

    static func installedModels() async throws -> [String] {
        let models = try await send("api/tags")["models"] as? [[String: Any]] ?? []
        return models.compactMap { ($0["name"] as? String)?.replacing(/:latest$/, with: "") }.sorted()
    }

    /// Downloads a model and reports progress from 0 to 1.
    static func install(_ model: LocalModel, progress: @escaping @Sendable (Double) -> Void) async throws {
        let lines = stream(request("api/pull", ["model": model.source])) { $0 }
        for try await line in lines {
            guard let json = json(line) else { continue }
            if let error = json["error"] as? String { throw TranslationError(error) }
            if let total = json["total"] as? Double, let done = json["completed"] as? Double, total > 50_000_000 {
                progress(done / total)
            }
        }
        let recipe: [String: Any] = ["model": model.id, "from": model.source, "stream": false]
        try await send("api/create", recipe.merging(model.overrides) { $1 })
        // Drop the second name for the same files.
        _ = try? await send("api/delete", ["model": model.source], method: "DELETE")
    }
}

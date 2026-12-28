import AppKit
import Foundation

struct TranslationRequest: Sendable {
    let text: String
    /// The sentence the text came from. Without it, "current" in a physics book becomes "at the moment".
    let context: String
    let language: Language

    /// Longer passages carry their own context, and small models tend to translate past the end when given more.
    var needsContext: Bool { text.split(separator: " ").count <= 8 && context.count > text.count + 3 }
}

struct TranslationError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

protocol Translator: Sendable {
    /// Streams the translation in pieces.
    func translate(_ request: TranslationRequest) -> AsyncThrowingStream<String, Error>
    /// Called when a selection starts, so that a local model is loaded by the time it ends.
    func prepare() async
}

extension Translator {
    func prepare() async {}
}

/// The instructions for general models.
private enum Prompt {
    static func system(_ language: Language) -> String {
        """
        You translate what a reader has marked in a book into \(language.promptName). Reply with the translation \
        of the marked text only: no notes, no quotation marks, no alternatives. When a sentence is given for \
        context, use it to choose the right meaning and grammatical form, but do not translate the rest of it. \
        Use the established \(language.promptName) term for technical words. The text was read from the screen, \
        so silently correct obvious misread letters. Leave formulas, symbols and units as they are.
        """
    }

    static func user(_ request: TranslationRequest) -> String {
        request.needsContext
            ? "Sentence for context: \(request.context)\n\nMarked text: \(request.text)"
            : "Marked text: \(request.text)"
    }
}

// MARK: - On this Mac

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
        let isHunyuan = model.lowercased().contains("hy-mt")
        let messages: [[String: String]] = isHunyuan
            ? [["role": "user", "content": Self.hunyuanPrompt(request)]]
            : [["role": "system", "content": Prompt.system(request.language)], ["role": "user", "content": Prompt.user(request)]]
        let body: [String: Any] = [
            "model": model, "messages": messages, "stream": true, "think": false, "keep_alive": "5m",
            "options": Self.options,
        ]
        let name = LocalModel.all.first { $0.id == model }?.title ?? model
        return stream(Ollama.request("api/chat", body), notFound: "\(name) is not on this Mac yet. Download it in Gloss's settings.") { line in
            guard let json = json(line) else { return nil }
            if let error = json["error"] as? String { throw TranslationError(error) }
            return (json["message"] as? [String: Any])?["content"] as? String
        }
    }

    /// Hy-MT is trained on these exact prompts.
    private static func hunyuanPrompt(_ request: TranslationRequest) -> String {
        let language = request.language.promptName
        if !request.needsContext {
            return "Translate the following text into \(language). Note that you should only output the translated "
                + "result without any additional explanation:\n\n\(request.text)"
        }
        return "[Background Information]\n\(request.context)\n\nPlease translate the following text into \(language), "
            + "taking the provided background information into consideration.\n\n[Source Text]\n\(request.text)"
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

// MARK: - Claude

struct ClaudeTranslator: Translator {
    static let models: [(id: String, name: String)] = [
        ("claude-opus-5-6", "Opus 5.6, most careful"),
        ("claude-sonnet-5-6", "Sonnet 5.6"),
        ("claude-haiku-5-5", "Haiku 5.5, fastest and cheapest"),
    ]

    let key: String
    let model: String

    func translate(_ request: TranslationRequest) -> AsyncThrowingStream<String, Error> {
        guard !key.isEmpty else { return .failing("Add your Claude API key in Settings.") }
        var body: [String: Any] = [
            "model": model, "max_tokens": 8000, "stream": true,
            "system": Prompt.system(request.language),
            "messages": [["role": "user", "content": Prompt.user(request)]],
            "output_config": ["effort": "low"],
        ]
        var http = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: 30)
        http.setValue(key, forHTTPHeaderField: "x-api-key")
        http.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        if model.hasPrefix("claude-haiku") {
            // Only Haiku can skip thinking, which is what makes it the quick choice.
            body["thinking"] = ["type": "disabled"]
        } else {
            // If a safety filter wrongly declines a passage, another Claude model answers.
            body["fallbacks"] = "default"
            http.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        http.httpMethod = "POST"
        http.httpBody = try? JSONSerialization.data(withJSONObject: body)

        return stream(http) { line in
            guard let json = event(line) else { return nil }
            switch json["type"] as? String {
            case "content_block_delta":
                return (json["delta"] as? [String: Any])?["text"] as? String
            case "message_delta" where (json["delta"] as? [String: Any])?["stop_reason"] as? String == "refusal":
                throw TranslationError("Claude declined to translate this.")
            case "error":
                throw TranslationError(message(in: json) ?? "Claude returned an error.")
            default:
                return nil
            }
        }
    }
}

// MARK: - OpenAI-compatible

struct OpenAITranslator: Translator {
    let address: String
    let key: String
    let model: String

    func translate(_ request: TranslationRequest) -> AsyncThrowingStream<String, Error> {
        guard let base = URL(string: address), base.host() != nil else { return .failing("Check the address in Settings.") }
        guard !model.isEmpty else { return .failing("Add a model name in Settings.") }
        var http = URLRequest(url: base.appending(path: "chat/completions"), timeoutInterval: 30)
        http.httpMethod = "POST"
        if !key.isEmpty { http.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        http.httpBody = try? JSONSerialization.data(withJSONObject: [
            "model": model, "stream": true,
            "messages": [
                ["role": "system", "content": Prompt.system(request.language)],
                ["role": "user", "content": Prompt.user(request)],
            ],
        ] as [String: Any])
        return stream(http) { line in
            guard let json = event(line) else { return nil }
            if let message = message(in: json) { throw TranslationError(message) }
            let choice = (json["choices"] as? [[String: Any]])?.first
            return (choice?["delta"] as? [String: Any])?["content"] as? String
        }
    }
}

// MARK: - Streaming

/// Sends a request and turns each line of the reply into a piece of text.
private func stream(
    _ request: URLRequest, notFound: String? = nil, _ parse: @escaping @Sendable (String) throws -> String?
) -> AsyncThrowingStream<String, Error> {
    AsyncThrowingStream { continuation in
        let task = Task {
            do {
                var request = request
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 404, let notFound { throw TranslationError(notFound) }
                guard status == 200 else {
                    var body = Data()
                    for try await byte in bytes { body.append(byte) }
                    let json = json(String(decoding: body, as: UTF8.self))
                    throw TranslationError(json.flatMap(message(in:)) ?? "The service returned error \(status).")
                }
                for try await line in bytes.lines {
                    if let text = try parse(line) { continuation.yield(text) }
                }
                continuation.finish()
            } catch let error as URLError where error.code == .cannotConnectToHost {
                continuation.finish(throwing: TranslationError("Could not connect to \(request.url?.host() ?? "the service")."))
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
    }
}

private func json(_ line: String) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any]
}

/// The JSON in a server-sent event line.
private func event(_ line: String) -> [String: Any]? {
    line.hasPrefix("data:") ? json(String(line.dropFirst(5))) : nil
}

private func message(in json: [String: Any]) -> String? {
    (json["error"] as? [String: Any])?["message"] as? String ?? json["error"] as? String
}

private extension AsyncThrowingStream where Element == String, Failure == Error {
    static func failing(_ message: String) -> Self {
        Self { $0.finish(throwing: TranslationError(message)) }
    }
}

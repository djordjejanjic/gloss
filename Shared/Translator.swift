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

enum Prompt {
    /// The conversation for models that take a list of messages.
    static func messages(for model: String, _ request: TranslationRequest) -> [[String: String]] {
        model.lowercased().contains("hy-mt")
            ? [["role": "user", "content": hunyuan(request)]]
            : [["role": "system", "content": system(request.language)], ["role": "user", "content": user(request)]]
    }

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

    /// Hy-MT is trained on these exact prompts.
    private static func hunyuan(_ request: TranslationRequest) -> String {
        let language = request.language.promptName
        if !request.needsContext {
            return "Translate the following text into \(language). Note that you should only output the translated "
                + "result without any additional explanation:\n\n\(request.text)"
        }
        return "[Background Information]\n\(request.context)\n\nPlease translate the following text into \(language), "
            + "taking the provided background information into consideration.\n\n[Source Text]\n\(request.text)"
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
            "messages": Prompt.messages(for: model, request),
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
func stream(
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

func json(_ line: String) -> [String: Any]? {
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

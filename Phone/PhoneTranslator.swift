import Foundation

/// Translates with the model on the iPhone. Nothing leaves the phone.
struct PhoneTranslator: Translator {
    #if canImport(llama)
    func prepare() async {
        try? await PhoneModel.shared.load(ModelFile.place)
    }

    func translate(_ request: TranslationRequest) -> AsyncThrowingStream<String, Error> {
        // This is the published chat format of the model.
        let prompt = "<|startoftext|>" + Prompt.messages(for: "hy-mt", request)[0]["content"]! + "<|extra_0|>"
        return AsyncThrowingStream { stream in
            let work = Task {
                do {
                    guard await ModelFile.shared.state == .ready else {
                        throw TranslationError("Download the model in Gloss first.")
                    }
                    try await PhoneModel.shared.load(ModelFile.place)
                    try await PhoneModel.shared.answer(prompt) { stream.yield($0) }
                    stream.finish()
                } catch {
                    stream.finish(throwing: error)
                }
            }
            stream.onTermination = { _ in work.cancel() }
        }
    }

    /// Gives the memory back, so that the book stays open behind Gloss.
    static func rest() async { await PhoneModel.shared.unload() }
    #else
    func translate(_ request: TranslationRequest) -> AsyncThrowingStream<String, Error> {
        .failing("Only an iPhone can run the model, not the simulator.")
    }

    static func rest() async {}
    #endif
}

#if canImport(llama)
import Foundation
import llama

/// Runs a translation model on the iPhone itself, with llama.cpp. It does one translation at a time.
actor PhoneModel {
    static let shared = PhoneModel()

    /// The model blocks its thread while it works, so it gets a thread of its own.
    private let queue = DispatchSerialQueue(label: "com.sysi.gloss.model", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private var file: URL?
    private var model: OpaquePointer?
    private var context: OpaquePointer?
    private var rest: Task<Void, Error>?

    func load(_ file: URL) throws {
        // The reader can have left while this waited for its turn.
        try Task.checkCancellation()
        defer { restSoon() }
        if self.file == file, context != nil { return }
        unload()
        llama_log_set({ _, _, _ in }, nil)
        llama_backend_init()

        Self.readAhead(file)
        var options = llama_model_default_params()
        options.load_mode = LLAMA_LOAD_MODE_MMAP
        guard let model = llama_model_load_from_file(file.path, options) else {
            throw TranslationError("The model on this iPhone can't be opened. Remove it in Gloss and download it again.")
        }
        var shape = llama_context_default_params()
        shape.n_ctx = 2048
        shape.n_batch = 512
        shape.n_ubatch = 512
        guard let context = llama_init_from_model(model, shape) else {
            llama_model_free(model)
            throw TranslationError("This iPhone has too little free memory for the model.")
        }
        self.file = file
        self.model = model
        self.context = context
    }

    /// The model is used from the file itself, so iOS can take the memory back at any time. Page by page, the first
    /// use of the file is slow. Reading it in large parts first is faster, and does nothing when iOS still has it.
    private static func readAhead(_ file: URL) {
        let handle = open(file.path, O_RDONLY)
        guard handle >= 0 else { return }
        defer { close(handle) }
        let size = Int(lseek(handle, 0, SEEK_END)), part = 16 << 20
        DispatchQueue.concurrentPerform(iterations: 4) { lane in
            let buffer = UnsafeMutableRawPointer.allocate(byteCount: part, alignment: 16384)
            defer { buffer.deallocate() }
            for start in stride(from: lane * part, to: size, by: 4 * part) {
                _ = pread(handle, buffer, part, off_t(start))
            }
        }
    }

    /// The model needs memory only while there is something to translate.
    private func restSoon() {
        rest?.cancel()
        rest = Task {
            try await Task.sleep(for: .seconds(30))
            try Task.checkCancellation()
            unload()
        }
    }

    func unload() {
        rest?.cancel()
        if let context { llama_free(context) }
        if let model { llama_model_free(model) }
        (file, model, context) = (nil, nil, nil)
    }

    /// Continues the text until the model says it is done.
    func answer(_ prompt: String, piece: @Sendable (String) -> Void) throws {
        guard let model, let context, let words = llama_model_get_vocab(model) else {
            throw TranslationError("The model is not loaded.")
        }
        // The time starts again when the answer is complete.
        defer { restSoon() }
        var tokens = [llama_token](repeating: 0, count: prompt.utf8.count + 8)
        let count = llama_tokenize(words, prompt, Int32(prompt.utf8.count), &tokens, Int32(tokens.count), false, true)
        let room = Int(llama_n_ctx(context))
        guard count > 0, Int(count) < room / 2 else { throw TranslationError("Select fewer words.") }
        tokens.removeSubrange(Int(count)...)

        llama_memory_clear(llama_get_memory(context), true)
        let batch = llama_batch_ext_init(context)
        defer { llama_batch_ext_free(batch) }
        let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params())
        defer { llama_sampler_free(sampler) }
        llama_sampler_chain_add(sampler, llama_sampler_init_greedy())

        var position: llama_pos = 0
        func read(_ part: ArraySlice<llama_token>, last: Bool) throws {
            llama_batch_ext_clear(batch)
            for (n, token) in part.enumerated() {
                let index = llama_batch_ext_add_token(batch, 0, token)
                guard index >= 0, llama_batch_ext_set_pos(batch, index, &position) else {
                    throw TranslationError("The model can't read this text.")
                }
                position += 1
                if last, n == part.count - 1 { _ = llama_batch_ext_set_output_logits(batch, index, true) }
            }
            guard llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch) == 0 else {
                throw TranslationError("The model stopped. Try again.")
            }
        }
        for start in stride(from: 0, to: tokens.count, by: 512) {
            try Task.checkCancellation()
            let end = min(start + 512, tokens.count)
            try read(tokens[start..<end], last: end == tokens.count)
        }

        // One letter can be spread over two tokens.
        var bytes: [UInt8] = []
        while Int(position) < room {
            try Task.checkCancellation()
            let token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(words, token) { break }
            var buffer = [CChar](repeating: 0, count: 256)
            let length = llama_token_to_piece(words, token, &buffer, Int32(buffer.count), 0, false)
            if length > 0 { bytes += buffer[..<Int(length)].map(UInt8.init(bitPattern:)) }
            if let text = String(validating: bytes, as: UTF8.self) {
                if !text.isEmpty { piece(text) }
                bytes = []
            }
            try read([token], last: true)
        }
    }
}
#endif

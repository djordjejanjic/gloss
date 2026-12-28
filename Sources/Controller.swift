import AppKit
import Carbon.HIToolbox
import os

/// Hold the key, select words, let go, read the translation.
@MainActor
final class Controller {
    private let settings = Settings.shared
    private let overlay = OverlayPanel()
    private let log = Logger(subsystem: "com.sysi.gloss", category: "selection")

    private var monitors: [Any] = []
    private var start: CGPoint?
    private var work: Task<Void, Never>?
    /// Shows "…" when finding the words or the first word of the translation takes a moment.
    private var wait: Task<Void, Error>?
    private lazy var escape = EscapeKey { [weak self] in self?.dismiss() }

    init() {
        // Watching the mouse needs no permission, and the clicks still reach the app they are meant for.
        watch(.leftMouseDown) { controller, _ in controller.mouseDown() }
        watch(.leftMouseUp) { controller, event in controller.mouseUp(clicks: event.clickCount) }
        watch(.rightMouseDown) { controller, _ in controller.dismiss() }
        watch(.scrollWheel) { controller, event in if event.momentumPhase == [] { controller.dismiss() } }
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    // Selecting in a window behind another one also activates its app. That should not cancel anything.
                    if let self, self.overlay.canvas.isShowingBubble { self.dismiss() }
                }
            }
        }
    }

    private func watch(_ events: NSEvent.EventTypeMask, _ action: @escaping @MainActor (Controller, NSEvent) -> Void) {
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] event in
            if let self { action(self, event) }
        }
        if let monitor { monitors.append(monitor) }
    }

    // MARK: Selecting

    private func mouseDown() {
        dismiss()
        guard settings.holdKey.isHeld else { return }
        start = NSEvent.mouseLocation
        let translator = settings.translator
        Task { await translator.prepare() }
    }

    /// A drag, or a double-click on one word. A single click with the key held is left to the app.
    private func mouseUp(clicks: Int) {
        guard let start else { return }
        self.start = nil
        let end = NSEvent.mouseLocation
        guard clicks > 1 || hypot(end.x - start.x, end.y - start.y) > 4 else { return }
        translate(Drag(start: start, end: end))
    }

    func translate(_ drag: Drag) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(drag.end) }) else { return }
        dismiss()
        escape.isActive = true
        let area = drag.area.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        wait = Task {
            try await Task.sleep(for: .milliseconds(350))
            show("…", over: area, on: screen)
        }
        work = Task {
            var anchor = area
            do {
                let request: TranslationRequest
                if let selection = await selection(drag) {
                    log.info("used the selected text: \(SelectedText.report, privacy: .public)")
                    if let rect = selection.rect { anchor = rect.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY) }
                    request = TranslationRequest(text: selection.text, context: selection.context, language: settings.language)
                } else {
                    log.info("read the screen: \(SelectedText.report, privacy: .public)")
                    guard let passage = try await passageOnScreen(screen, drag, message: {
                        wait?.cancel()
                        show($0, over: anchor, on: screen)
                    }) else { return dismiss() }
                    try Task.checkCancellation()
                    overlay.canvas.marks = passage.marks
                    anchor = passage.marks.dropFirst().reduce(passage.marks[0]) { $0.union($1) }
                    overlay.cover(screen)
                    request = TranslationRequest(text: passage.text, context: passage.context, language: settings.language)
                }
                guard !request.text.isEmpty else { return dismiss() }
                try await stream(request, over: anchor, on: screen)
            } catch {
                guard !Task.isCancelled else { return }
                wait?.cancel()
                show(error.localizedDescription, over: anchor, on: screen)
            }
        }
    }

    /// Apps update their selection a moment after the mouse goes up, so this asks a few times.
    private func selection(_ drag: Drag) async -> SelectedText.Selection? {
        guard SelectedText.isAllowed else { return nil }
        for attempt in 0..<6 {
            try? await Task.sleep(for: .milliseconds(attempt < 3 ? 50 : 150))
            if Task.isCancelled { return nil }
            if let selection = SelectedText.read(drag, usingPointer: attempt >= 2) { return selection }
        }
        return nil
    }

    private func passageOnScreen(
        _ screen: NSScreen, _ drag: Drag, message: (String) -> Void
    ) async throws -> Passage? {
        guard CGPreflightScreenCaptureAccess() else {
            throw TranslationError(SelectedText.isAllowed
                ? "Gloss did not get this text from the app. To read it from the screen, allow Screen Recording in Gloss's settings."
                : "Allow Accessibility in Gloss's settings, so that it can see the text you select.")
        }
        if !Reader.isReady {
            message("Getting ready to read the screen. This happens once and takes about half a minute.")
        }
        let origin = screen.frame.origin
        let started = ContinuousClock.now
        let page = try await Reader.read(screen, around: drag.area.offsetBy(dx: -origin.x, dy: -origin.y))
        log.info("found \(page.lines.count) lines in \((ContinuousClock.now - started).description, privacy: .public)")
        let from = CGPoint(x: drag.start.x - origin.x, y: drag.start.y - origin.y)
        let to = CGPoint(x: drag.end.x - origin.x, y: drag.end.y - origin.y)
        guard let first = page.word(at: from) ?? page.word(at: to) else {
            log.info("no words at the ends of the drag")
            return nil
        }
        return page.passage(from: first, to: page.word(near: to, inColumnOf: first))
    }

    // MARK: Translating

    private func stream(_ request: TranslationRequest, over anchor: CGRect, on screen: NSScreen) async throws {
        let translator = settings.translator
        if translator is OllamaTranslator { try await Ollama.start() }
        var text = ""
        for try await piece in translator.translate(request) {
            text += piece
            let shown = request.language.fixingScript(text.trimmingCharacters(in: .whitespacesAndNewlines))
            guard !shown.isEmpty, !Task.isCancelled else { continue }
            wait?.cancel()
            show(shown, over: anchor, on: screen)
        }
        try Task.checkCancellation()
        if text.isEmpty { throw TranslationError("No translation came back.") }
    }

    private func show(_ text: String, over anchor: CGRect, on screen: NSScreen) {
        guard !Task.isCancelled, escape.isActive else { return }
        overlay.cover(screen)
        overlay.canvas.showBubble(text, over: anchor, theme: settings.theme)
    }

    private func dismiss() {
        work?.cancel()
        work = nil
        wait?.cancel()
        wait = nil
        start = nil
        escape.isActive = false
        overlay.canvas.marks = []
        overlay.canvas.hideBubble()
        overlay.orderOut(nil)
    }
}

/// Catches Esc while the bubble is showing. A hot key needs no permission, unlike watching the keyboard.
@MainActor
private final class EscapeKey {
    private var hotKey: EventHotKeyRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            MainActor.assumeIsolated { Unmanaged<EscapeKey>.fromOpaque(context!).takeUnretainedValue().action() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            if isActive {
                let id = EventHotKeyID(signature: 0x474C_4F53, id: 1)
                RegisterEventHotKey(UInt32(kVK_Escape), 0, id, GetApplicationEventTarget(), 0, &hotKey)
            } else if let hotKey {
                UnregisterEventHotKey(hotKey)
                self.hotKey = nil
            }
        }
    }
}

#if DEBUG
import AppKit

/// Checks the app without anyone holding a key.
///
///     Gloss -image page.png -from 0.5,0.4 -to 0.6,0.4 -out result.png   reads a picture, draws the result to a file
///                                                                      -prepare YES waits for the accurate recognition
///     Gloss -live YES -from 700,400 -to 800,400                         translates a place on the real screen
///     Gloss -install hy-mt3                                            installs a local model
///     Gloss -openSettings YES                                         opens Settings right away
@MainActor
enum Probe {
    static func run(_ controller: Controller) -> Bool {
        let d = UserDefaults.standard
        func point(_ key: String) -> CGPoint {
            let parts = (d.string(forKey: key) ?? "0,0").split(separator: ",").compactMap { Double($0) }
            return CGPoint(x: parts[0], y: parts[1])
        }
        if let id = d.string(forKey: "install"), let model = LocalModel.all.first(where: { $0.id == id }) {
            Task {
                do {
                    try await Ollama.install(model) { print("progress", Int($0 * 100)) }
                    print("installed:", try await Ollama.installedModels())
                } catch { print("error:", error) }
                exit(0)
            }
            return true
        }
        if let path = d.string(forKey: "image") {
            Task {
                do { try await draw(path, from: point("from"), to: point("to"), out: d.string(forKey: "out")!) } catch { print("error:", error) }
                exit(0)
            }
            return true
        }
        if d.bool(forKey: "live") {
            Task {
                await Reader.prepare(for: Settings.shared.bookLanguage)
                controller.translate(Drag(start: point("from"), end: point("to")))
                try? await Task.sleep(for: .seconds(d.string(forKey: "stay").flatMap(Double.init) ?? 3))
                exit(0)
            }
            return true
        }
        return false
    }

    private static func draw(_ path: String, from: CGPoint, to: CGPoint, out: String) async throws {
        let image = NSImage(contentsOfFile: path)!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        let size = CGSize(width: image.width / 2, height: image.height / 2)
        if UserDefaults.standard.bool(forKey: "prepare") { await Reader.prepare(for: Settings.shared.bookLanguage) }
        let clock = ContinuousClock()
        var mark = clock.now
        func scaled(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }
        let region = Reader.region(around: Drag(start: scaled(from), end: scaled(to)).area, in: size)
        let part = image.cropping(to: CGRect(
            x: region.minX * 2, y: (size.height - region.maxY) * 2, width: region.width * 2, height: region.height * 2))!
        let page = try await Reader.read(part, in: Settings.shared.bookLanguage, size: region.size, origin: region.origin)
        print("read page:", clock.now - mark)
        guard let anchor = page.word(at: scaled(from)) else { return print("no word there") }
        let passage = page.passage(from: anchor, to: page.word(near: scaled(to), inColumnOf: anchor))
        print("marked:", passage.text, "\ncontext:", passage.context)

        let settings = Settings.shared
        await settings.translator.prepare()
        mark = clock.now
        var text = ""
        for try await piece in settings.translator.translate(.init(text: passage.text, context: passage.context, language: settings.language)) {
            if text.isEmpty { print("first words:", clock.now - mark) }
            text += piece
        }
        text = settings.language.fixingScript(text.trimmingCharacters(in: .whitespacesAndNewlines))
        print("translation:", text, clock.now - mark)

        let view = OverlayView()
        view.frame = CGRect(origin: .zero, size: size)
        view.safeArea = view.bounds
        // With `-selected YES`, the bubble goes where it goes for text that the app itself has selected.
        let isSelected = UserDefaults.standard.bool(forKey: "selected")
        view.marks = isSelected ? [] : passage.marks
        let place = passage.marks.dropFirst().reduce(passage.marks[0]) { $0.union($1) }
        view.showBubble(text, over: isSelected ? Drag(start: scaled(from), end: scaled(to)).area : place, theme: settings.theme)
        let backdrop = NSImageView(image: NSImage(cgImage: image, size: size))
        backdrop.frame = view.bounds
        let root = NSView(frame: view.bounds)
        root.addSubview(backdrop)
        root.addSubview(view)
        let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = root
        root.layoutSubtreeIfNeeded()
        let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
        root.cacheDisplay(in: root.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(filePath: out))
    }
}
#endif

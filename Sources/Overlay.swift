import AppKit

/// A clear sheet over one screen that shows the bubble. Clicks go through it.
final class OverlayPanel: NSPanel {
    let canvas = OverlayView()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        animationBehavior = .none
        ignoresMouseEvents = true
        contentView = canvas
    }

    func cover(_ screen: NSScreen) {
        setFrame(screen.frame, display: true)
        canvas.safeArea = NSRect(
            x: screen.visibleFrame.minX - screen.frame.minX, y: screen.visibleFrame.minY - screen.frame.minY,
            width: screen.visibleFrame.width, height: screen.visibleFrame.height)
        orderFrontRegardless()
    }
}

final class OverlayView: NSView {
    /// The part of the screen not covered by the menu bar and Dock.
    var safeArea: CGRect = .zero

    private let bubble = Bubble()

    /// Words read from the screen. Selected text needs no marks, because the app shows its own.
    var marks: [CGRect] = [] { didSet { needsDisplay = true } }
    var isShowingBubble: Bool { !bubble.isHidden }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(bubble)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(red: 1, green: 0.82, blue: 0, alpha: 0.34).setFill()
        for mark in marks {
            NSBezierPath(roundedRect: mark.insetBy(dx: -2, dy: -1), xRadius: 2, yRadius: 2).fill()
        }
    }

    // MARK: Bubble

    func showBubble(_ text: String, over anchor: CGRect, theme: Theme) {
        bubble.text = text
        bubble.theme = theme
        let size = bubble.fittingSize(maxWidth: min(440, safeArea.width - 24))
        let gap: CGFloat = 7
        var origin = CGPoint(x: anchor.midX - size.width / 2, y: anchor.maxY + gap)
        if origin.y + size.height > safeArea.maxY - 4 { origin.y = anchor.minY - gap - size.height }
        origin.x = min(max(origin.x, safeArea.minX + 12), safeArea.maxX - 12 - size.width)
        origin.y = max(origin.y, safeArea.minY + 4)
        bubble.frame = CGRect(origin: origin, size: size).integral
        bubble.isHidden = false
    }

    func hideBubble() { bubble.isHidden = true }
}

/// The translation: plain type on a solid patch. The thin edge keeps it visible on a page of the same colour.
private final class Bubble: NSView {
    private let label = NSTextField(wrappingLabelWithString: "")
    private let padding = CGSize(width: 11, height: 7)

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.borderWidth = 0.5
        layer?.cornerRadius = 5
        layer?.shadowOpacity = 0.22
        layer?.shadowRadius = 5
        layer?.shadowOffset = CGSize(width: 0, height: -1.5)
        label.font = .systemFont(ofSize: 15)
        label.isSelectable = false
        addSubview(label)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError() }

    var theme = Theme.dark {
        didSet {
            layer?.backgroundColor = NSColor(theme.background).cgColor
            layer?.borderColor = NSColor(white: theme.hasDarkText ? 0 : 1, alpha: 0.22).cgColor
            label.textColor = NSColor(theme.text)
        }
    }

    var text: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }

    func fittingSize(maxWidth: CGFloat) -> CGSize {
        let limit = CGSize(width: maxWidth - 2 * padding.width, height: 10_000)
        let text = label.sizeThatFits(limit)
        return CGSize(width: ceil(text.width) + 2 * padding.width, height: ceil(text.height) + 2 * padding.height)
    }

    override func layout() {
        super.layout()
        label.frame = bounds.insetBy(dx: padding.width, dy: padding.height)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }
}

extension NSColor {
    convenience init(_ c: Theme.RGB) { self.init(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1) }
}

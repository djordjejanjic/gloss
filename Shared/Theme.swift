/// The colours of the bubble. Text is black or white, whichever reads better on the patch.
enum Theme: String, CaseIterable, Identifiable, Sendable {
    case light, dark, red, yellow, green, blue

    struct RGB: Equatable, Sendable {
        let red, green, blue: Double
        init(_ hex: UInt32) {
            red = Double(hex >> 16 & 0xFF) / 255
            green = Double(hex >> 8 & 0xFF) / 255
            blue = Double(hex & 0xFF) / 255
        }
    }

    var id: Self { self }
    var name: String { rawValue.capitalized }

    var background: RGB {
        switch self {
        case .light: RGB(0xFCFCFA)
        case .dark: RGB(0x1C1C1C)
        case .red: RGB(0xA61E1E)
        case .yellow: RGB(0xFFD951)
        case .green: RGB(0x1B5E38)
        case .blue: RGB(0x1D4B9C)
        }
    }

    var hasDarkText: Bool { self == .light || self == .yellow }
    var text: RGB { hasDarkText ? RGB(0x171717) : RGB(0xFFFFFF) }
}

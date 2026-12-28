import SwiftUI

/// Six small bubbles, each in its own colours.
struct ThemePicker: View {
    @Binding var theme: Theme

    #if os(macOS)
    private let patch = CGSize(width: 32, height: 22)
    #else
    private let patch = CGSize(width: 34, height: 34)
    #endif

    var body: some View {
        HStack(spacing: patch.height > 30 ? 2 : 8) {
            ForEach(Theme.allCases) { option in
                let shape = RoundedRectangle(cornerRadius: 4)
                Button { theme = option } label: {
                    Text("Aa")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(option.text))
                        .frame(width: patch.width, height: patch.height)
                        .background(Color(option.background), in: shape)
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

extension Color {
    init(_ c: Theme.RGB) { self.init(.sRGB, red: c.red, green: c.green, blue: c.blue) }
}

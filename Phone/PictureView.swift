import SwiftUI

/// The page as it was on the screen. A drag marks words, and the translation comes above them.
struct PictureView: View {
    let picture: Reading.Picture
    let reading: Reading

    var body: some View {
        let edge = picture.edgeColor
        GeometryReader { outer in
            let insets = outer.safeAreaInsets
            GeometryReader { full in
                let scale = min(full.size.width / picture.size.width, full.size.height / picture.size.height)
                let shown = CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
                let origin = CGPoint(x: (full.size.width - shown.width) / 2, y: (full.size.height - shown.height) / 2)
                let marks = reading.marks.map {
                    CGRect(x: origin.x + $0.minX * scale, y: origin.y + $0.minY * scale, width: $0.width * scale, height: $0.height * scale)
                }
                let onPicture = { (p: CGPoint) in CGPoint(x: (p.x - origin.x) / scale, y: (p.y - origin.y) / scale) }
                ZStack(alignment: .topLeading) {
                    Color(edge)
                    Image(decorative: picture.image, scale: 1)
                        .resizable()
                        .frame(width: shown.width, height: shown.height)
                        .offset(x: origin.x, y: origin.y)
                    // The real clock is on top of the picture, so the clock in the picture is covered.
                    Color(edge).frame(height: insets.top)
                    Canvas { context, _ in
                        for mark in marks {
                            context.fill(
                                Path(roundedRect: mark.insetBy(dx: -2, dy: -1), cornerRadius: 2),
                                with: .color(Color(.sRGB, red: 1, green: 0.82, blue: 0, opacity: 0.34)))
                        }
                    }
                    if let text = reading.bubble, let first = marks.first {
                        BubblePlace(words: marks.dropFirst().reduce(first) { $0.union($1) }, insets: insets) {
                            BubbleText(text: text, theme: Settings.shared.theme)
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { reading.dragged(from: onPicture($0.startLocation), to: onPicture($0.location)) }
                        .onEnded { reading.lifted(from: onPicture($0.startLocation), at: onPicture($0.location)) })
            }
            .ignoresSafeArea()
        }
        .preferredColorScheme(edge.isDark ? .dark : .light)
        .persistentSystemOverlays(.hidden)
    }
}

private struct BubbleText: View {
    let text: String
    let theme: Theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        Text(text)
            .accessibilityIdentifier("translation")
            .font(.body)
            .foregroundStyle(Color(theme.text))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(theme.background), in: shape)
            .overlay(shape.strokeBorder((theme.hasDarkText ? Color.black : .white).opacity(0.22), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.22), radius: 5, y: 1.5)
    }
}

/// Puts the bubble above the words, or below them when there is no room above.
private struct BubblePlace: Layout {
    let words: CGRect
    let insets: EdgeInsets

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let gap: CGFloat = 8
        let safe = CGRect(x: 12, y: insets.top + 4, width: bounds.width - 24, height: bounds.height - insets.top - insets.bottom - 8)
        for bubble in subviews {
            let size = bubble.sizeThatFits(ProposedViewSize(width: min(420, safe.width), height: nil))
            var y = words.minY - gap - size.height
            if y < safe.minY { y = words.maxY + gap }
            y = max(min(y, safe.maxY - size.height), safe.minY)
            let x = min(max(words.midX - size.width / 2, safe.minX), safe.maxX - size.width)
            bubble.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: ProposedViewSize(size))
        }
    }
}

private extension Reading.Picture {
    /// The colour of the paper: one pixel at the left edge, just below the clock.
    var edgeColor: Theme.RGB {
        var pixel: [UInt8] = [255, 255, 255, 255]
        let place = CGRect(x: 4, y: min(200, image.height - 1), width: 1, height: 1)
        if let dot = image.cropping(to: place), let space = CGColorSpace(name: CGColorSpace.sRGB),
           let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            context.draw(dot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return Theme.RGB(UInt32(pixel[0]) << 16 | UInt32(pixel[1]) << 8 | UInt32(pixel[2]))
    }
}

private extension Theme.RGB {
    var isDark: Bool { 0.299 * red + 0.587 * green + 0.114 * blue < 0.5 }
}

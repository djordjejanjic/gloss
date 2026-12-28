import CoreGraphics

/// The path of the pointer over the words, in AppKit's screen coordinates.
struct Drag {
    let start: CGPoint
    let end: CGPoint

    /// About where the words are: from the first line to the last, with half a line on each side.
    var area: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(start.x - end.x), height: abs(start.y - end.y))
            .insetBy(dx: 0, dy: -12)
    }

    func isNear(_ rect: CGRect) -> Bool { rect.intersects(area.insetBy(dx: -30, dy: -18)) }
}

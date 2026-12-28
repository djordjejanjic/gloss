import AppKit
import ApplicationServices

/// Gets the text that is selected in another app, with its sentence and place on screen.
/// This is the exact text of the book. It needs the Accessibility permission.
@MainActor
enum SelectedText {
    struct Selection {
        let text: String
        let context: String
        /// In AppKit's screen coordinates. Nil when the app doesn't say.
        let rect: CGRect?
    }

    static var isAllowed: Bool { AXIsProcessTrusted() }

    static func askPermission() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    /// The selection made by a drag between two points. An older selection somewhere else doesn't count.
    static func read(from start: CGPoint, to end: CGPoint) -> Selection? {
        let drag = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(start.x - end.x), height: abs(start.y - end.y))
        for element in candidates(at: start) {
            guard let selection = webSelection(in: element) ?? plainSelection(in: element) else { continue }
            if let rect = selection.rect, !rect.intersects(drag.insetBy(dx: -30, dy: -30)) { continue }
            return selection
        }
        return nil
    }

    /// The element under the pointer and the focused one, each with the elements that contain it.
    private static func candidates(at point: CGPoint) -> [AXUIElement] {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.5)
        let flipped = flip(CGRect(origin: point, size: .zero)).origin
        var hit: AXUIElement?
        AXUIElementCopyElementAtPosition(system, Float(flipped.x), Float(flipped.y), &hit)

        var result: [AXUIElement] = []
        for first in [hit, element(system, kAXFocusedUIElementAttribute)] {
            var next = first
            for _ in 0..<12 {
                guard let current = next else { break }
                AXUIElementSetMessagingTimeout(current, 0.5)
                result.append(current)
                next = element(current, kAXParentAttribute)
            }
        }
        return result
    }

    // MARK: Books, Safari, Mail and other apps that show web content

    private static func webSelection(in element: AXUIElement) -> Selection? {
        guard let range = value(element, "AXSelectedTextMarkerRange"), CFGetTypeID(range) == AXTextMarkerRangeGetTypeID() else { return nil }
        let text = BookText.clean(value(element, "AXStringForTextMarkerRange", range) as? String ?? "")
        guard !text.isEmpty else { return nil }

        let start = AXTextMarkerRangeCopyStartMarker(range as! AXTextMarkerRange)
        let sentence = value(element, "AXSentenceTextMarkerRangeForTextMarker", start)
            .flatMap { value(element, "AXStringForTextMarkerRange", $0) as? String }
        let rect = value(element, "AXBoundsForTextMarkerRange", range).flatMap(rect)
        return Selection(text: BookText.trim(text), context: BookText.clean(sentence ?? ""), rect: rect)
    }

    // MARK: PDFs and ordinary text

    private static func plainSelection(in element: AXUIElement) -> Selection? {
        let text = BookText.clean(value(element, kAXSelectedTextAttribute) as? String ?? "")
        guard !text.isEmpty else { return nil }
        var context = ""
        var bounds: CGRect?
        var range = CFRange()
        if let selected = value(element, kAXSelectedTextRangeAttribute), CFGetTypeID(selected) == AXValueGetTypeID(),
           AXValueGetValue(selected as! AXValue, .cfRange, &range) {
            bounds = value(element, kAXBoundsForRangeParameterizedAttribute, selected).flatMap(rect)
            // Enough text on both sides to hold the whole sentence.
            let total = value(element, kAXNumberOfCharactersAttribute) as? Int ?? range.location + range.length
            let from = max(range.location - 400, 0)
            var wide = CFRange(location: from, length: min(range.location + range.length + 400, total) - from)
            if let wideValue = AXValueCreate(.cfRange, &wide),
               let around = value(element, kAXStringForRangeParameterizedAttribute, wideValue) as? String,
               let marked = Range(NSRange(location: range.location - from, length: range.length), in: around) {
                context = BookText.clean(BookText.sentences(in: around, touching: marked))
            }
        }
        return Selection(text: BookText.trim(text), context: context, rect: bounds)
    }

    // MARK: Accessibility calls

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success ? result : nil
    }

    private static func value(_ element: AXUIElement, _ attribute: String, _ parameter: CFTypeRef) -> CFTypeRef? {
        var result: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(element, attribute as CFString, parameter, &result)
        return status == .success ? result : nil
    }

    private static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let result = value(element, attribute), CFGetTypeID(result) == AXUIElementGetTypeID() else { return nil }
        return (result as! AXUIElement)
    }

    private static func rect(_ value: CFTypeRef) -> CGRect? {
        var rect = CGRect.zero
        guard CFGetTypeID(value) == AXValueGetTypeID(), AXValueGetValue(value as! AXValue, .cgRect, &rect),
              rect.width > 0, rect.height > 0 else { return nil }
        return flip(rect)
    }

    /// Accessibility measures from the top of the main screen, AppKit from the bottom.
    private static func flip(_ rect: CGRect) -> CGRect {
        let height = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }
}

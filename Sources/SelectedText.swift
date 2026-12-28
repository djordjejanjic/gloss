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

    /// What the last call found, for the log. It holds sizes and places, never the text.
    private(set) static var report = ""

    /// The selection made by a drag. An older selection in another app doesn't count.
    /// Books often doesn't report its selection. With `usingPointer`, the text between the ends of the drag also counts.
    static func read(_ drag: Drag, usingPointer: Bool) -> Selection? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.5)
        report = "drag \(brief(drag.area))"
        let pointed = [drag.start, drag.end].compactMap { element(at: $0, in: system) }
        let focused = element(system, kAXFocusedUIElementAttribute)
        let app = pointed.first.map(processID)

        let deadline = ContinuousClock.now + .seconds(1)
        var seen = Set<AXUIElement>()
        var elements: [AXUIElement] = []
        for first in pointed + [focused].compactMap({ $0 }) {
            var next: AXUIElement? = first
            while let current = next, ContinuousClock.now < deadline, seen.insert(current).inserted {
                AXUIElementSetMessagingTimeout(current, 0.5)
                next = element(current, kAXParentAttribute)
                elements.append(current)
                guard let selection = webSelection(in: current) ?? plainSelection(in: current) else { continue }
                report += ", \(selection.text.count) characters at \(selection.rect.map(brief) ?? "no place")"
                // Books can give a wrong place for the right text, so the place alone doesn't rule out a selection.
                let isNear = selection.rect.map(drag.isNear) ?? true
                guard isNear || app == nil || processID(current) == app else { continue }
                return Selection(text: selection.text, context: selection.context, rect: isNear ? selection.rect : nil)
            }
        }
        report += ", looked at \(seen.count) elements from \(pointed.map { value($0, kAXRoleAttribute) as? String ?? "?" })"
        guard usingPointer, pointed.count == 2 else { return nil }

        // What the pointer touched has to hold the first and the last word, or the app and Gloss measure differently.
        let touched = pointed.map { BookText.clean(value($0, kAXValueAttribute) as? String ?? "") }
        for current in elements where ContinuousClock.now < deadline {
            guard let selection = webText(in: current, between: drag) else { continue }
            let words = selection.text.split(separator: " ")
            let isTouched = touched.allSatisfy { text in
                [words.first, words.last].compactMap { $0 }.contains { text.contains($0) }
            }
            let isNear = selection.rect.map(drag.isNear) ?? true
            report += ", between the points \(selection.text.count) characters at \(selection.rect.map(brief) ?? "no place")"
                + (isTouched ? "" : ", not what the pointer touched")
            return isTouched ? Selection(text: selection.text, context: selection.context, rect: isNear ? selection.rect : nil) : nil
        }
        report += ", no text between the points"
        return nil
    }

    private static func element(at point: CGPoint, in system: AXUIElement) -> AXUIElement? {
        let flipped = flip(CGRect(origin: point, size: .zero)).origin
        var hit: AXUIElement?
        let status = AXUIElementCopyElementAtPosition(system, Float(flipped.x), Float(flipped.y), &hit)
        if let hit { return hit }

        // The system doesn't always know what is under the pointer, for example on a second screen. The app knows.
        guard let owner = windowOwner(at: flipped) else {
            report += ", nothing under the pointer (\(status.rawValue))"
            return nil
        }
        let app = AXUIElementCreateApplication(owner)
        AXUIElementSetMessagingTimeout(app, 0.5)
        let second = AXUIElementCopyElementAtPosition(app, Float(flipped.x), Float(flipped.y), &hit)
        report += ", asked the app (\(status.rawValue), \(second.rawValue))"
        return hit
    }

    /// The app whose window is in front at this place, measured from the top of the main screen.
    private static func windowOwner(at point: CGPoint) -> pid_t? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.first { window in
            guard window[kCGWindowLayer] as? Int == 0, let place = window[kCGWindowBounds],
                  let bounds = CGRect(dictionaryRepresentation: place as! CFDictionary) else { return false }
            return bounds.contains(point)
        }?[kCGWindowOwnerPID] as? pid_t
    }

    private static func processID(_ element: AXUIElement) -> pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        return pid
    }

    private static func brief(_ rect: CGRect) -> String {
        "\(Int(rect.minX)),\(Int(rect.minY)) \(Int(rect.width))x\(Int(rect.height))"
    }

    // MARK: Books, Safari, Mail and other apps that show web content

    private static func webSelection(in element: AXUIElement) -> Selection? {
        guard let range = value(element, "AXSelectedTextMarkerRange"), CFGetTypeID(range) == AXTextMarkerRangeGetTypeID() else { return nil }
        return webText(in: element, range as! AXTextMarkerRange)
    }

    /// The whole words from one end of the drag to the other. The app doesn't need to report a selection for this.
    private static func webText(in element: AXUIElement, between drag: Drag) -> Selection? {
        let markers = [drag.start, drag.end].compactMap { point -> CFTypeRef? in
            var flipped = flip(CGRect(origin: point, size: .zero)).origin
            return AXValueCreate(.cgPoint, &flipped).flatMap { value(element, "AXTextMarkerForPosition", $0) }
        }
        guard markers.count == 2,
              let range = value(element, "AXTextMarkerRangeForUnorderedTextMarkers", markers as CFArray),
              CFGetTypeID(range) == AXTextMarkerRangeGetTypeID() else { return nil }
        var start = AXTextMarkerRangeCopyStartMarker(range as! AXTextMarkerRange)
        var end = AXTextMarkerRangeCopyEndMarker(range as! AXTextMarkerRange)
        if let word = value(element, "AXLeftWordTextMarkerRangeForTextMarker", start), CFGetTypeID(word) == AXTextMarkerRangeGetTypeID() {
            start = AXTextMarkerRangeCopyStartMarker(word as! AXTextMarkerRange)
        }
        if let word = value(element, "AXRightWordTextMarkerRangeForTextMarker", end), CFGetTypeID(word) == AXTextMarkerRangeGetTypeID() {
            end = AXTextMarkerRangeCopyEndMarker(word as! AXTextMarkerRange)
        }
        return webText(in: element, AXTextMarkerRangeCreate(kCFAllocatorDefault, start, end))
    }

    private static func webText(in element: AXUIElement, _ range: AXTextMarkerRange) -> Selection? {
        let text = BookText.clean(value(element, "AXStringForTextMarkerRange", range) as? String ?? "")
        guard !text.isEmpty else {
            report += ", a range without text"
            return nil
        }
        let start = AXTextMarkerRangeCopyStartMarker(range)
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

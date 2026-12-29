import AppKit
import ScreenCaptureKit

extension Reader {
    /// The part of a screen or picture to read: the words, and enough around them for the sentence and the column.
    static func region(around words: CGRect, in size: CGSize) -> CGRect {
        words.insetBy(dx: -700, dy: -300).intersection(CGRect(origin: .zero, size: size)).integral
    }

    /// Reads the part of a screen around the words. All places are measured from the bottom left of the screen.
    @MainActor
    static func read(_ screen: NSScreen, around words: CGRect, in language: BookLanguage, wordsAt points: [CGPoint]) async throws -> Page {
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == id }) else {
            throw TranslationError("This screen can't be read.")
        }
        let ours = content.applications.filter { $0.processID == getpid() }
        let filter = SCContentFilter(display: display, excludingApplications: ours, exceptingWindows: [])
        let configuration = SCStreamConfiguration()
        // Small text on a 1x display is read more reliably when enlarged.
        let scale = max(screen.backingScaleFactor, 2)
        let region = region(around: words, in: screen.frame.size)
        // Here the place is measured from the top.
        configuration.sourceRect = CGRect(
            x: region.minX, y: screen.frame.height - region.maxY, width: region.width, height: region.height)
        configuration.width = Int(region.width * scale)
        configuration.height = Int(region.height * scale)
        // Without this, a 1x display is not enlarged: its picture fills only one corner, and every word is in the wrong place.
        configuration.scalesToFit = true
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return try await read(image, in: language, size: region.size, origin: region.origin, wordsAt: points)
    }
}

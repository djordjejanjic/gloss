import AppKit
import ScreenCaptureKit

extension Reader {
    /// Reads one screen, without Gloss's own windows.
    @MainActor
    static func read(_ screen: NSScreen) async throws -> Page {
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
        configuration.width = Int(screen.frame.width * scale)
        configuration.height = Int(screen.frame.height * scale)
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return try await read(image, size: screen.frame.size)
    }
}

import SwiftUI

@main
struct PhoneApp: App {
    @Environment(\.scenePhase) private var phase
    @UIApplicationDelegateAdaptor private var delegate: PhoneDelegate
    private let reading = Reading.shared

    init() {
        #if DEBUG
        // Launch with `-picture <path>` to open a picture right away.
        if let path = UserDefaults.standard.string(forKey: "picture"), let data = FileManager.default.contents(atPath: path) {
            try? Reading.shared.open(data)
        }
        #endif
        let language = Settings.shared.bookLanguage
        Task.detached(priority: .utility) { await Reader.prepare(for: language) }
    }

    var body: some Scene {
        WindowGroup {
            if let picture = reading.picture {
                PictureView(picture: picture, reading: reading)
            } else {
                PhoneSettingsView()
            }
        }
        .onChange(of: phase) {
            // The picture shows what was on the screen, so it goes when the reader goes back to the book.
            if phase == .background {
                reading.close()
                // iOS can stop the app at any time now, so ask for the moment that this takes.
                let time = UIApplication.shared.beginBackgroundTask()
                Task {
                    await PhoneTranslator.rest()
                    UIApplication.shared.endBackgroundTask(time)
                }
            }
        }
    }
}

/// The system wakes the app here when the model has arrived while Gloss was closed.
private final class PhoneDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        ModelFile.shared.finishedInBackground = completionHandler
    }
}

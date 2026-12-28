import SwiftUI

@main
struct PhoneApp: App {
    @Environment(\.scenePhase) private var phase
    private let reading = Reading.shared

    init() {
        #if DEBUG
        // Launch with `-picture <path>` to open a picture right away.
        if let path = UserDefaults.standard.string(forKey: "picture"), let data = FileManager.default.contents(atPath: path) {
            try? Reading.shared.open(data)
        }
        #endif
        Task.detached(priority: .utility) { await Reader.warmUp() }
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
            if phase == .background { reading.close() }
        }
    }
}

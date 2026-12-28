import AppKit
import SwiftUI

@main
@MainActor
final class GlossApp: NSObject, NSApplicationDelegate {
    private var controller: Controller?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?

    static func main() {
        let app = NSApplication.shared
        let delegate = GlossApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        addMenu()
        controller = Controller()
        Task.detached(priority: .utility) { await Reader.warmUp() }
        #if DEBUG
        if Probe.run(controller!) { return }
        #endif
        if UserDefaults.standard.bool(forKey: "openSettings") { openSettings() }
        openSettingsIfSomethingIsMissing()
    }

    /// Opening the app again shows Settings, in case the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    private func openSettingsIfSomethingIsMissing() {
        guard SelectedText.isAllowed else { return openSettings() }
        guard Settings.shared.engine == .local else { return }
        guard Ollama.isInstalled else { return openSettings() }
        Task {
            // If Ollama is not running yet, nothing is known to be missing.
            guard let models = try? await Ollama.installedModels() else { return }
            if !models.contains(Settings.shared.localModel) { openSettings() }
        }
    }

    private func addMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "character.book.closed", accessibilityDescription: "Gloss")
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Quit Gloss", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        item.menu = menu
        statusItem = item

        // Text fields need an Edit menu for Paste to work.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        edit.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        let main = NSMenu()
        main.addItem(NSMenuItem())
        main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = main
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window.title = "Gloss"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

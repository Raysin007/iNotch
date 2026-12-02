import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let controller = NotchController()
    private var services: NotchServices?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.start()

        let services = NotchServices(model: controller.model)
        services.start()
        self.services = services

        installStatusItem()
    }

    func applicationWillTerminate(_ notification: Notification) {
        services?.stop()
    }

    /// `notch://...` links. Only arrives when the app runs from a bundle whose
    /// Info.plist declares the scheme (see Scripts/bundle.sh).
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let services else { return }
        ActivityURLHandler.handle(urls, store: services.activityStore)
    }

    /// A status bar item so there is always a way to quit the app.
    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Notch") {
            item.button?.image = image
        } else {
            item.button?.title = "Notch"
        }

        let menu = NSMenu()
        menu.addItem(
            NSMenuItem(
                title: "Quit Notch",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )
        item.menu = menu
        statusItem = item
    }
}

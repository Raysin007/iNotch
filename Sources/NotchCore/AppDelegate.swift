import AppKit

/// Swift note: `public` makes a type visible to other modules. The thin
/// `NotchApp` executable lives in its own module and only needs this one type.
@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private let controller = NotchController()
    private var services: NotchServices?
    private var statusItem: NSStatusItem?
    private var settingsWindow: SettingsWindowController?

    public override init() {
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        controller.start()

        let services = NotchServices(model: controller.model)
        services.start()
        self.services = services

        installStatusItem()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        services?.stop()
        NotchTerminalSession.shared.stop()
    }

    /// `notch://...` links. Only arrives when the app runs from a bundle whose
    /// Info.plist declares the scheme (see Scripts/bundle.sh).
    public func application(_ application: NSApplication, open urls: [URL]) {
        guard let services else { return }
        ActivityURLHandler.handle(urls, store: services.activityStore)
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(model: controller.model, settings: .shared)
        }
        settingsWindow?.show()
    }

    /// A status bar item so there is always a way to reach settings and quit.
    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "iNotch") {
            item.button?.image = image
        } else {
            item.button?.title = "iNotch"
        }

        let menu = NSMenu()
        let settings = NSMenuItem(title: "Settings\u{2026}", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(
                title: "Quit iNotch",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )
        item.menu = menu
        statusItem = item
    }
}

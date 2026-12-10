import AppKit
import NotchCore

// Entry point. The app runs as an accessory: no Dock icon, no main menu,
// only the notch panel and a small status bar item.
//
// Swift note: `@main` asdasdasdasdasdmarks the type that starts the program. Its `main()`
// function is marked `@MainActor` so the compiler knows it runs on the main
// thread, which is what AppKit and our `@MainActor` classes require. Plain
// top-level code in a `main.swift` file does not get that guarantee, which is
// why the original version did not compile.
@main
struct NotchAppMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)

        // `NSApplication.delegate` is a weak reference. Swift may free a local
        // right after its last use, so keep `delegate` alive for as long as
        // the app runs. `run()` does not return until the app quits.
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

import Foundation

/// Watches system volume and display brightness and writes `hud` into the
/// model for a short time after each change.
///
/// STUB: step 3 replaces this file.
@MainActor
final class HUDMonitor {
    let model: NotchViewModel

    init(model: NotchViewModel) {
        self.model = model
    }

    func start() {}
    func stop() {}
}

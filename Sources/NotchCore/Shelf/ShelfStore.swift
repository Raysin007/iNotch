import Foundation

/// Keeps the files on the shelf and persists them between launches.
///
/// STUB: step 4 replaces this file.
@MainActor
final class ShelfStore {
    let model: NotchViewModel

    init(model: NotchViewModel) {
        self.model = model
    }

    func start() {}
}

import Foundation
import NotchProtocol

/// Listens on the Unix domain socket and feeds requests to the store.
///
/// STUB: step 2 replaces this file.
@MainActor
final class ActivityServer {
    let store: ActivityStore

    init(store: ActivityStore) {
        self.store = store
    }

    func start() {}
    func stop() {}
}

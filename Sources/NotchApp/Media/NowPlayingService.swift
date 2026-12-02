import Foundation

/// Watches media apps and writes `nowPlaying` into the model.
///
/// STUB: step 3 replaces this file.
@MainActor
final class NowPlayingService {
    let model: NotchViewModel

    init(model: NotchViewModel) {
        self.model = model
    }

    func start() {}
    func stop() {}
}

import Foundation

/// Asks for calendar access and keeps `nextEvent` in the model current.
///
/// STUB: step 5 replaces this file.
@MainActor
final class CalendarService {
    let model: NotchViewModel

    init(model: NotchViewModel) {
        self.model = model
    }

    func start() {}
    func stop() {}
}

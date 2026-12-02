import AppKit
import Foundation
import NotchProtocol

/// Owns the list of live activities in the view model. Applies requests from
/// the socket server and the URL scheme, announces finished activities for a
/// few seconds, and expires old finished ones.
///
/// STUB: step 2 replaces this file.
@MainActor
final class ActivityStore {
    let model: NotchViewModel

    init(model: NotchViewModel) {
        self.model = model
    }

    /// Applies one request and returns the response to send back.
    func apply(_ request: Request) -> Response {
        .failure("activities are not implemented yet")
    }
}

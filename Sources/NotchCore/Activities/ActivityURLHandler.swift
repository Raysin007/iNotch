import Foundation
import NotchProtocol

/// Turns `notch://push?title=...` URLs into requests for the store.
///
/// The system only delivers these when the app runs from a bundle whose
/// Info.plist declares the `notch` scheme (see Scripts/bundle.sh). The parsing
/// itself lives in `Request(url:)` so the tests can cover it without a bundle.
@MainActor
enum ActivityURLHandler {
    static func handle(_ urls: [URL], store: ActivityStore) {
        for url in urls {
            guard var request = Request(url: url) else {
                NotchLog.error("url", "ignored URL that is not a notch command: \(url.absoluteString)")
                continue
            }
            // A link has no terminal behind it, so mark where it came from.
            if request.source == nil { request.source = "url" }

            let response = store.apply(request)
            if response.ok {
                NotchLog.debug("url", "\(request.command.rawValue) id=\(response.id ?? "-") from \(url.absoluteString)")
            } else {
                NotchLog.error("url", "\(request.command.rawValue) failed: \(response.error ?? "unknown error") for \(url.absoluteString)")
            }
        }
    }
}

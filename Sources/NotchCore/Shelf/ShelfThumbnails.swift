import AppKit
import QuickLookThumbnailing

/// Makes small preview images for shelf items.
///
/// Quick Look is the same engine Finder uses for its previews. It renders real
/// thumbnails for images, PDFs, documents and anything with a Quick Look
/// plugin, but it takes a moment, so callers show the plain file icon first.
///
/// Swift note: `final class` with no stored state is just a namespace for the
/// two methods. It is a class rather than an enum so a store can hold one.
final class ShelfThumbnailLoader {
    /// The file's icon, as Finder shows it. Instant, no disk access to speak of.
    func icon(for url: URL) -> NSImage {
        NSWorkspace.shared.icon(forFile: url.path)
    }

    /// Renders a Quick Look thumbnail and calls `completion` on the main actor
    /// with the image, or nil when Quick Look has nothing better than the icon.
    ///
    /// Swift note: `@escaping` marks a closure that outlives the call it is
    /// passed to, here because the work finishes later on another thread.
    func thumbnail(for url: URL, completion: @escaping @MainActor (NSImage?) -> Void) {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let size = CGSize(width: NotchTheme.Size.thumbnail, height: NotchTheme.Size.thumbnail)
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: size,
            scale: scale,
            representationTypes: .thumbnail
        )

        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, error in
            if let error {
                // Common for file types without a Quick Look plugin. The icon stays.
                NotchLog.debug("shelf", "no thumbnail for \(url.lastPathComponent): \(error.localizedDescription)")
            }
            let image = representation?.nsImage
            Task { @MainActor in
                completion(image)
            }
        }
    }
}

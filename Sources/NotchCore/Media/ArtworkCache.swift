import AppKit
import Foundation

/// Downloads cover art by URL (Spotify) and keeps the last few results.
/// Only one download runs at a time; while it runs, other requests return nil
/// and the caller tries again on its next poll.
@MainActor
final class ArtworkCache {
    private var byURL: [URL: Data] = [:]
    private var order: [URL] = []
    private var inFlight: URL?
    private let limit = 8
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Cached bytes for the URL, or nil. A miss starts a download in the
    /// background unless one is already running.
    func artwork(for url: URL) -> Data? {
        if let data = byURL[url] { return data }
        guard inFlight == nil else { return nil }
        inFlight = url
        Task { [weak self] in
            await self?.download(url)
        }
        return nil
    }

    private func download(_ url: URL) async {
        // Swift note: `defer` runs its block when the enclosing scope ends, on
        // every path out of the function, like `finally`.
        defer { inFlight = nil }
        do {
            let (data, response) = try await session.data(from: url)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            guard (200..<300).contains(status) else {
                NotchLog.error("media", "Artwork download failed with HTTP \(status): \(url)")
                return
            }
            store(ArtworkScaler.thumbnail(from: data) ?? data, for: url)
        } catch {
            NotchLog.error("media", "Artwork download failed: \(error.localizedDescription)")
        }
    }

    private func store(_ data: Data, for url: URL) {
        byURL[url] = data
        order.append(url)
        while order.count > limit {
            byURL.removeValue(forKey: order.removeFirst())
        }
    }
}

/// Shrinks cover art to a small square PNG so the model stays light and the
/// views do not decode a full size image on every redraw.
enum ArtworkScaler {
    static let side: CGFloat = 160

    static func thumbnail(from data: Data) -> Data? {
        guard let image = NSImage(data: data) else { return nil }
        let size = NSSize(width: side, height: side)
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(side),
            pixelsHigh: Int(side),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        image.draw(
            in: NSRect(origin: .zero, size: size),
            from: .zero,
            operation: .copy,
            fraction: 1
        )
        return bitmap.representation(using: .png, properties: [:])
    }
}

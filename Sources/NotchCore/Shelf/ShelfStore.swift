import AppKit
import Foundation
import NotchProtocol

/// Keeps the files on the shelf and persists them between launches.
///
/// The list itself lives in `model.shelfItems` so the views redraw when it
/// changes. This class owns every change to that list, writes it to
/// `shelf.json` after each one, and caches thumbnails for the views.
///
/// Swift note: `ObservableObject` is what lets a SwiftUI view watch this class.
/// Every property marked `@Published` tells the view to redraw when it changes,
/// much like a store in a web framework. The view model is observed the same way.
@MainActor
final class ShelfStore: ObservableObject {
    /// The most items the shelf holds. Adding more drops the oldest.
    static let capacity = 12

    /// The store the running app created, so views that only receive the view
    /// model can still reach it. Weak, so tests that create their own stores
    /// do not keep them alive by accident.
    ///
    /// Swift note: `weak` means this reference does not keep the object alive.
    /// When the last strong owner lets go, this becomes nil on its own.
    static weak var active: ShelfStore?

    let model: NotchViewModel

    /// Where `shelf.json` lives. Injectable so tests use a temp folder.
    let directory: URL

    /// Thumbnails by standardized file URL. Not persisted; rebuilt on demand.
    @Published private(set) var thumbnails: [URL: NSImage] = [:]

    private let thumbnailLoader = ShelfThumbnailLoader()
    private var pendingThumbnails: Set<URL> = []

    init(model: NotchViewModel, directory: URL = SocketPath.supportDirectory()) {
        self.model = model
        self.directory = directory
        ShelfStore.active = self
    }

    /// Loads the saved list and drops entries whose file is gone.
    func start() {
        load()
        for item in model.shelfItems {
            requestThumbnail(for: item)
        }
        NotchLog.debug("shelf", "started with \(model.shelfItems.count) item(s) from \(fileURL.path)")
    }

    // MARK: - Changing the list

    /// Puts files on the shelf, newest first. A file already on the shelf moves
    /// to the front instead of appearing twice. Keeps at most `capacity` items.
    func add(urls: [URL]) {
        let incoming = urls
            .filter(\.isFileURL)
            .map(\.standardizedFileURL)
        guard !incoming.isEmpty else { return }

        // One timestamp for the whole drop, so files dropped together keep the
        // order they arrived in after a restart too (the load sorts by this).
        let now = Date()
        var items = model.shelfItems
        var fresh: [ShelfItem] = []
        for url in incoming where !fresh.contains(where: { $0.url == url }) {
            items.removeAll { $0.url.standardizedFileURL == url }
            fresh.append(ShelfItem(url: url, addedAt: now))
            NotchLog.debug("shelf", "added \(url.lastPathComponent)")
        }

        items = fresh + items
        if items.count > ShelfStore.capacity {
            let dropped = items[ShelfStore.capacity...]
            for item in dropped {
                NotchLog.debug("shelf", "dropped oldest \(item.name) to stay at \(ShelfStore.capacity)")
            }
            items = Array(items.prefix(ShelfStore.capacity))
        }

        model.shelfItems = items
        save()

        for item in fresh {
            requestThumbnail(for: item)
        }
    }

    func remove(id: ShelfItem.ID) {
        guard let index = model.shelfItems.firstIndex(where: { $0.id == id }) else { return }
        let item = model.shelfItems.remove(at: index)
        NotchLog.debug("shelf", "removed \(item.name)")
        save()
    }

    func clear() {
        guard !model.shelfItems.isEmpty else { return }
        NotchLog.debug("shelf", "cleared \(model.shelfItems.count) item(s)")
        model.shelfItems = []
        save()
    }

    // MARK: - Acting on an item

    /// Opens the file in its default app. A file that has disappeared since it
    /// was shelved is removed instead.
    func open(item: ShelfItem) {
        guard FileManager.default.fileExists(atPath: item.url.path) else {
            NotchLog.debug("shelf", "\(item.name) no longer exists, removing it")
            remove(id: item.id)
            return
        }
        NotchLog.debug("shelf", "opening \(item.name)")
        NSWorkspace.shared.open(item.url)
    }

    /// Shows the file selected in a Finder window.
    func reveal(item: ShelfItem) {
        NotchLog.debug("shelf", "revealing \(item.name)")
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    // MARK: - Thumbnails

    /// The best image we have right now: the Quick Look thumbnail once it has
    /// arrived, the file's icon until then.
    func image(for item: ShelfItem) -> NSImage {
        thumbnails[item.url.standardizedFileURL] ?? thumbnailLoader.icon(for: item.url)
    }

    /// Starts generating a thumbnail if none is cached or in flight.
    func requestThumbnail(for item: ShelfItem) {
        let url = item.url.standardizedFileURL
        guard thumbnails[url] == nil, !pendingThumbnails.contains(url) else { return }
        pendingThumbnails.insert(url)

        thumbnailLoader.thumbnail(for: url) { [weak self] image in
            guard let self else { return }
            self.pendingThumbnails.remove(url)
            if let image {
                self.thumbnails[url] = image
            }
        }
    }

    // MARK: - Persistence

    var fileURL: URL {
        directory.appendingPathComponent("shelf.json")
    }

    private func load() {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            // No file yet is the normal first launch, not an error worth logging.
            model.shelfItems = []
            return
        }

        do {
            let decoded = try ShelfStore.decoder().decode([ShelfItem].self, from: data)
            let present = decoded.filter { FileManager.default.fileExists(atPath: $0.url.path) }
            for missing in decoded where !present.contains(missing) {
                NotchLog.debug("shelf", "dropped \(missing.name), file no longer exists")
            }
            model.shelfItems = present.sorted { $0.addedAt > $1.addedAt }
            if present.count != decoded.count {
                save()
            }
        } catch {
            NotchLog.error("shelf", "could not read \(fileURL.path): \(error.localizedDescription)")
            model.shelfItems = []
        }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try ShelfStore.encoder().encode(model.shelfItems)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            NotchLog.error("shelf", "could not save \(fileURL.path): \(error.localizedDescription)")
        }
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

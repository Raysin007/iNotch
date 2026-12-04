import AppKit
import NotchProtocol

/// Shows browser downloads in ~/Downloads as live activities: a pill with
/// progress while one runs, then "Downloaded" with a click that shows the
/// file in Finder.
///
/// Watches the folder with a file system event source, and while something
/// is downloading also looks once a second, because a file growing inside
/// the folder does not count as a change to the folder itself.
///
/// Permission: macOS asks once before an app reads the Downloads folder
/// (Privacy & Security > Files and Folders). Info.plist carries the reason,
/// NSDownloadsFolderUsageDescription
/// (https://developer.apple.com/documentation/bundleresources/information-property-list/nsdownloadsfolderusagedescription).
@MainActor
final class DownloadsWatcher {
    static let source = "downloads"
    static let deniedHint = "Allow iNotch under System Settings > Privacy & Security > Files and Folders > Downloads"
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!

    private let model: NotchViewModel
    private let store: ActivityStore
    private let folder: URL
    private let now: () -> Date
    private var tracker = DownloadTracker()
    private var folderSource: DispatchSourceFileSystemObject?
    private var pollTask: Task<Void, Never>?

    init(model: NotchViewModel, store: ActivityStore, folder: URL? = nil, now: @escaping () -> Date = Date.init) {
        self.model = model
        self.store = store
        self.folder = folder ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        self.now = now
    }

    func start() {
        guard folderSource == nil else { return }
        scan()
        guard model.downloadsStatus == .active else { return }
        // Swift note: O_EVTONLY opens the folder only to watch it, so it
        // never keeps a disk from being ejected.
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scan() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        folderSource = source
    }

    func stop() {
        folderSource?.cancel()
        folderSource = nil
        pollTask?.cancel()
        pollTask = nil
        tracker = DownloadTracker()
        model.downloadsStatus = .idle
        for activity in model.activities where activity.source == Self.source && !activity.isFinished {
            _ = store.apply(Request(command: .remove, id: activity.id))
        }
    }

    /// Reads the folder once and turns what changed into activity requests.
    /// Internal so tests can drive it.
    func scan() {
        let entries: [DownloadEntry]
        do {
            entries = try Self.read(folder)
            model.downloadsStatus = .active
        } catch {
            model.downloadsStatus = .unavailable(Self.deniedHint)
            NotchLog.error("downloads", "cannot read \(folder.path): \(error.localizedDescription)")
            return
        }
        for event in tracker.update(entries: entries, now: now()) {
            post(event)
        }
        syncPolling()
    }

    private func post(_ event: DownloadEvent) {
        switch event {
        case .started(let id, let name):
            _ = store.apply(Request(command: .push, id: id, title: name, subtitle: "Downloading", icon: "arrow.down.circle", source: Self.source))
        case .progress(let id, let name, let bytes, let total, let speed):
            let progress = total.map { min(100, Double(bytes) / Double($0) * 100) }
            _ = store.apply(Request(command: .update, id: id, title: name, subtitle: Self.subtitle(bytes: bytes, total: total, speed: speed), progress: progress))
        case .finished(let id, let name, let size):
            let url = folder.appendingPathComponent(name)
            _ = store.apply(Request(command: .done, id: id, title: name, subtitle: "Downloaded, \(MonitorText.bytes(size))", url: url.absoluteString))
        case .gone(let id):
            _ = store.apply(Request(command: .remove, id: id))
        }
    }

    /// "12 MB of 80 MB, 2.1 MB/s", or without the total when the browser
    /// does not say it.
    static func subtitle(bytes: UInt64, total: UInt64?, speed: Double?) -> String {
        var text = MonitorText.bytes(bytes)
        if let total { text += " of \(MonitorText.bytes(total))" }
        if let speed, speed > 0 { text += ", \(MonitorText.speed(speed))" }
        return text
    }

    /// Looks once a second while something downloads, and not at all otherwise.
    private func syncPolling() {
        if tracker.isTracking, pollTask == nil {
            pollTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard let self, !Task.isCancelled else { return }
                    self.scan()
                }
            }
        } else if !tracker.isTracking {
            pollTask?.cancel()
            pollTask = nil
        }
    }

    static func read(_ folder: URL) throws -> [DownloadEntry] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        return urls.map { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            let isDirectory = values?.isDirectory ?? false
            var entry = DownloadEntry(
                name: url.lastPathComponent,
                isDirectory: isDirectory,
                size: UInt64(values?.fileSize ?? 0),
                modified: values?.contentModificationDate ?? .distantPast
            )
            if isDirectory, url.pathExtension.lowercased() == "download" {
                let info = safariProgress(in: url)
                entry.reportedBytes = info.bytes ?? folderSize(url)
                entry.reportedTotal = info.total
                entry.modified = max(entry.modified, newestModification(in: url))
            }
            return entry
        }
    }

    /// Safari keeps the progress in the bundle's Info.plist. The key names
    /// are not documented, so anything missing just means no total.
    static func safariProgress(in bundle: URL) -> (bytes: UInt64?, total: UInt64?) {
        guard let plist = NSDictionary(contentsOf: bundle.appendingPathComponent("Info.plist")) else { return (nil, nil) }
        func number(_ key: String) -> UInt64? { (plist[key] as? NSNumber).map { $0.uint64Value } }
        return (number("DownloadEntryProgressBytesSoFar"), number("DownloadEntryProgressTotalToLoad"))
    }

    private static func folderSize(_ url: URL) -> UInt64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + UInt64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    private static func newestModification(in url: URL) -> Date {
        let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }.max() ?? .distantPast
    }
}

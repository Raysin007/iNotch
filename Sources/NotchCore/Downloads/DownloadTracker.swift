import Foundation

/// One entry of the Downloads folder, as much as the tracker needs.
struct DownloadEntry: Equatable {
    var name: String
    var isDirectory: Bool
    var size: UInt64
    var modified: Date
    /// Safari only: bytes so far and total, from the Info.plist inside its
    /// `.download` bundle, when it has them.
    var reportedBytes: UInt64?
    var reportedTotal: UInt64?
}

/// A download in progress, found from the file browsers leave while they work.
///
/// Browsers write to a temporary name and rename it when they finish:
/// - Safari: `name.download`, a folder holding the partial file and an Info.plist
/// - Chrome, Edge, Brave, Arc and other Chromium browsers: `name.crdownload`
///   (first `Unconfirmed 123.crdownload`, renamed once the name is known)
/// - Firefox: `name.part`, next to an empty `name` placeholder
struct PartialDownload: Equatable {
    var marker: String
    var finalName: String
    var bytes: UInt64
    var total: UInt64?
    var modified: Date

    static let markerExtensions = ["download", "crdownload", "part"]

    init?(_ entry: DownloadEntry) {
        let ext = (entry.name as NSString).pathExtension.lowercased()
        guard Self.markerExtensions.contains(ext), !entry.name.hasPrefix(".") else { return nil }
        // Safari's marker is a folder; a file that happens to end in
        // .download is someone's finished file.
        if ext == "download", !entry.isDirectory { return nil }
        marker = entry.name
        finalName = (entry.name as NSString).deletingPathExtension
        bytes = entry.reportedBytes ?? entry.size
        total = entry.reportedTotal.flatMap { $0 > 0 ? $0 : nil }
        modified = entry.modified
    }
}

/// What changed between two looks at the Downloads folder.
enum DownloadEvent: Equatable {
    case started(id: String, name: String)
    case progress(id: String, name: String, bytes: UInt64, total: UInt64?, bytesPerSecond: Double?)
    case finished(id: String, name: String, size: UInt64)
    /// Cancelled, failed, or stalled for too long. The activity goes away.
    case gone(id: String)
}

/// Compares each look at the Downloads folder with the one before and says
/// what happened. Pure: it is handed the folder listing and the time, so
/// tests can play out a download without a browser.
struct DownloadTracker {
    /// A marker that has not changed for this long is treated as abandoned
    /// (a crashed browser leaves its .crdownload behind).
    static let stallSeconds: TimeInterval = 120
    /// Markers already sitting in the folder are only picked up if they
    /// changed this recently, so old leftovers do not show as downloading.
    static let freshSeconds: TimeInterval = 30

    private struct Tracked {
        var id: String
        var download: PartialDownload
        var lastGrowth: Date
        var speed: Double?
    }

    private var tracked: [String: Tracked] = [:]
    /// Markers that were stale and are being ignored, with the date they had.
    private var ignored: [String: Date] = [:]
    private var makeID: () -> String

    init(makeID: @escaping () -> String = { "download-" + String(UUID().uuidString.prefix(8)).lowercased() }) {
        self.makeID = makeID
    }

    var isTracking: Bool { !tracked.isEmpty }

    mutating func update(entries: [DownloadEntry], now: Date) -> [DownloadEvent] {
        let partials = Dictionary(entries.compactMap(PartialDownload.init).map { ($0.marker, $0) }, uniquingKeysWith: { first, _ in first })
        let files = Dictionary(entries.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var events: [DownloadEvent] = []

        // Markers that disappeared: finished if the final file is there,
        // otherwise cancelled or renamed.
        var vanished: [Tracked] = []
        for (marker, item) in tracked where partials[marker] == nil {
            tracked[marker] = nil
            if let file = files[item.download.finalName], partials[file.name] == nil {
                events.append(.finished(id: item.id, name: item.download.finalName, size: file.size))
            } else {
                vanished.append(item)
            }
        }
        ignored = ignored.filter { partials[$0.key] != nil }

        // New markers. A Chromium rename (Unconfirmed 123.crdownload to
        // name.crdownload) shows as one vanishing and one appearing in the
        // same look; the new one takes over the old one's activity.
        for (marker, download) in partials.sorted(by: { $0.key < $1.key }) where tracked[marker] == nil {
            if let since = ignored[marker] {
                if since == download.modified { continue }
                ignored[marker] = nil
            } else if now.timeIntervalSince(download.modified) > Self.freshSeconds {
                ignored[marker] = download.modified
                continue
            }
            if !vanished.isEmpty {
                let old = vanished.removeFirst()
                tracked[marker] = Tracked(id: old.id, download: download, lastGrowth: now, speed: nil)
                events.append(.progress(id: old.id, name: download.finalName, bytes: download.bytes, total: download.total, bytesPerSecond: nil))
            } else {
                let id = makeID()
                tracked[marker] = Tracked(id: id, download: download, lastGrowth: now, speed: nil)
                events.append(.started(id: id, name: download.finalName))
                events.append(.progress(id: id, name: download.finalName, bytes: download.bytes, total: download.total, bytesPerSecond: nil))
            }
        }
        events += vanished.map { .gone(id: $0.id) }

        // Markers still there: report growth, drop the ones that stalled.
        for (marker, download) in partials {
            guard var item = tracked[marker], item.download != download || now.timeIntervalSince(item.lastGrowth) > Self.stallSeconds else { continue }
            if download.bytes != item.download.bytes {
                let seconds = now.timeIntervalSince(item.lastGrowth)
                if seconds > 0, download.bytes > item.download.bytes {
                    item.speed = Double(download.bytes - item.download.bytes) / seconds
                }
                item.lastGrowth = now
                item.download = download
                tracked[marker] = item
                events.append(.progress(id: item.id, name: download.finalName, bytes: download.bytes, total: download.total, bytesPerSecond: item.speed))
            } else if now.timeIntervalSince(item.lastGrowth) > Self.stallSeconds {
                tracked[marker] = nil
                ignored[marker] = download.modified
                events.append(.gone(id: item.id))
            } else {
                item.download = download
                tracked[marker] = item
            }
        }
        return events
    }
}

import Foundation

/// Watches media apps and writes `nowPlaying` and `mediaStatus` into the model.
///
/// It polls every provider in turn: every 2 seconds while a media app is
/// running, every 10 seconds otherwise. A playing app wins over a paused one.
/// A paused track stays in the open view for a minute and then goes away.
@MainActor
final class NowPlayingService {
    let model: NotchViewModel

    /// The running service, so the card's buttons can reach the transport
    /// controls. The core builds the views with only the model, so this is the
    /// one hand off. Set in `start()`, cleared in `stop()`.
    private(set) static weak var current: NowPlayingService?

    private let providers: [NowPlayingProvider]
    private let now: () -> Date
    private var loop: Task<Void, Never>?
    private var pendingRefresh: Task<Void, Never>?

    /// Providers that answered "not permitted", with the time to try again.
    private var blockedUntil: [String: Date] = [:]
    /// Last known running state per bundle id, so the log notes transitions only.
    private var wasRunning: [String: Bool] = [:]
    private var pausedSince: Date?
    /// The provider behind the current `nowPlaying`, for transport commands.
    private var activeProvider: NowPlayingProvider?

    static let activeInterval: Duration = .seconds(2)
    static let idleInterval: Duration = .seconds(10)
    static let permissionRetry: TimeInterval = 5 * 60
    static let pausedVisibleSeconds: TimeInterval = 60

    /// Swift note: a class initializer that hands off to another one must be
    /// marked `convenience`. The other one, the designated init, sets the fields.
    convenience init(model: NotchViewModel) {
        self.init(
            model: model,
            providers: [
                ScriptingNowPlayingProvider(spec: .music),
                ScriptingNowPlayingProvider(spec: .spotify),
            ]
        )
    }

    init(model: NotchViewModel, providers: [NowPlayingProvider], now: @escaping () -> Date = Date.init) {
        self.model = model
        self.providers = providers
        self.now = now
    }

    func start() {
        guard loop == nil else { return }
        Self.current = self
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let anyRunning = await self.poll()
                try? await Task.sleep(for: anyRunning ? Self.activeInterval : Self.idleInterval)
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        pendingRefresh?.cancel()
        pendingRefresh = nil
        if Self.current === self { Self.current = nil }
    }

    // MARK: Transport

    func playPause() { send { $0.playPause() } }
    func next() { send { $0.next() } }
    func previous() { send { $0.previous() } }
    func seek(to seconds: TimeInterval) { send { $0.seek(to: seconds) } }

    private func send(_ command: (NowPlayingProvider) -> Void) {
        guard let activeProvider else { return }
        command(activeProvider)
        // The app needs a moment to act. Then read the new state instead of
        // waiting for the next scheduled poll.
        pendingRefresh?.cancel()
        pendingRefresh = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            _ = await self?.poll()
        }
    }

    // MARK: Polling

    /// Asks every provider and updates the model. Returns true when at least
    /// one media app is running, which picks the faster poll interval.
    @discardableResult
    func poll() async -> Bool {
        let time = now()
        var anyRunning = false
        var best: (info: NowPlayingInfo, provider: NowPlayingProvider)?
        var permissionMissing = false

        for provider in providers {
            let id = provider.bundleIdentifier

            if let until = blockedUntil[id] {
                if until > time {
                    permissionMissing = true
                    continue
                }
                blockedUntil.removeValue(forKey: id)
                NotchLog.debug("media", "Trying \(provider.name) again after the permission pause")
            }

            let running = provider.isAppRunning
            if wasRunning[id] != running {
                wasRunning[id] = running
                NotchLog.debug("media", "\(provider.name) is \(running ? "running" : "not running"), \(running ? "polling it" : "skipping it")")
            }
            guard running else { continue }
            anyRunning = true

            do {
                guard let info = try await provider.snapshot() else { continue }
                if info.isPlaying {
                    best = (info, provider)
                    break
                }
                if best == nil { best = (info, provider) }
            } catch NowPlayingError.notPermitted {
                blockedUntil[id] = time.addingTimeInterval(Self.permissionRetry)
                permissionMissing = true
                NotchLog.error("media", "Not permitted to control \(provider.name); pausing it for 5 minutes")
            } catch NowPlayingError.notRunning {
                NotchLog.debug("media", "\(provider.name) quit before the script ran")
            } catch {
                NotchLog.error("media", "\(provider.name) snapshot failed: \(error)")
            }
        }

        apply(best, permissionMissing: permissionMissing, at: time)
        return anyRunning
    }

    private func apply(
        _ best: (info: NowPlayingInfo, provider: NowPlayingProvider)?,
        permissionMissing: Bool,
        at time: Date
    ) {
        guard let best else {
            activeProvider = nil
            pausedSince = nil
            setNowPlaying(nil)
            setStatus(permissionMissing ? .unavailable(NowPlayingError.permissionHint) : .idle)
            return
        }

        activeProvider = best.provider
        var info = best.info

        if info.isPlaying {
            pausedSince = nil
        } else {
            // A different track than the one we were showing restarts the clock.
            if pausedSince == nil || model.nowPlaying?.title != info.title {
                pausedSince = time
            }
            if let since = pausedSince, time.timeIntervalSince(since) > Self.pausedVisibleSeconds {
                setNowPlaying(nil)
                setStatus(.idle)
                return
            }
        }

        // Keep the previous artwork while a download is still on its way.
        if info.artworkData == nil, let previous = model.nowPlaying,
           previous.title == info.title, previous.artist == info.artist {
            info.artworkData = previous.artworkData
        }

        setNowPlaying(info)
        setStatus(.active)
    }

    private func setNowPlaying(_ info: NowPlayingInfo?) {
        guard model.nowPlaying != info else { return }
        if let info {
            NotchLog.debug("media", "\(info.isPlaying ? "Playing" : "Paused"): \(info.title) by \(info.artist) (\(info.app.rawValue))")
        } else if model.nowPlaying != nil {
            NotchLog.debug("media", "Nothing playing")
        }
        model.nowPlaying = info
    }

    private func setStatus(_ status: FeatureStatus) {
        guard model.mediaStatus != status else { return }
        model.mediaStatus = status
    }
}

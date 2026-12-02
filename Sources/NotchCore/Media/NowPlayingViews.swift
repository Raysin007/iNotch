import SwiftUI

/// Left wing while music plays: the cover as a small rounded square, or a note.
struct NowPlayingCompactLeading: View {
    var info: NowPlayingInfo

    var body: some View {
        ArtworkView(data: info.artworkData, side: NotchTheme.Spacing.s6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.leading, NotchTheme.Spacing.s3)
            .animation(NotchTheme.quick, value: info.artworkData)
    }
}

/// Right wing while music plays: four bars bouncing like a small equalizer.
struct NowPlayingCompactTrailing: View {
    var info: NowPlayingInfo

    var body: some View {
        EqualizerBars(isPlaying: info.isPlaying)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .padding(.trailing, NotchTheme.Spacing.s3)
    }
}

/// The now playing card in the open notch: cover and titles on top, a seek
/// bar with times in the middle, transport buttons at the bottom.
struct NowPlayingCard: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        NotchCard {
            Group {
                if let info = model.nowPlaying {
                    TrackView(info: info)
                } else if case .unavailable(let message) = model.mediaStatus {
                    NotchHint(text: message, symbol: "exclamationmark.triangle")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    NotchHint(text: "Nothing playing", symbol: "music.note")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(NotchTheme.spring, value: model.nowPlaying == nil)
    }
}

/// One track: cover, title, artist, app, seek bar, times and transport.
///
/// The media app is only asked for its position every couple of seconds, so
/// between polls the elapsed time is advanced locally while playing. That is
/// what makes the bar glide instead of stepping.
private struct TrackView: View {
    var info: NowPlayingInfo

    /// The last position the app reported, and when the view saw it.
    @StateObject private var anchorElapsed = Local<Double>(0)
    @StateObject private var anchorDate = Local(Date())
    /// Ticks twice a second while playing, so the bar and the times move.
    @StateObject private var now = Local(Date())
    /// The position the user is dragging to, or just asked for, as a fraction.
    /// Shown until the app confirms a new position, so the bar does not snap
    /// back for a moment after a seek.
    @StateObject private var scrubFraction = Local<Double?>(nil)

    var body: some View {
        VStack(alignment: .leading, spacing: NotchTheme.Spacing.s2) {
            HStack(alignment: .center, spacing: NotchTheme.Spacing.s3) {
                ArtworkView(data: info.artworkData, side: NotchTheme.Size.artworkSmall)
                    .animation(NotchTheme.quick, value: info.artworkData)

                VStack(alignment: .leading, spacing: NotchTheme.Spacing.s1) {
                    Text(info.title)
                        .font(NotchTheme.Font.bodyStrong)
                        .foregroundStyle(NotchTheme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(info.artist)
                        .font(NotchTheme.Font.caption)
                        .foregroundStyle(NotchTheme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(appName(info.app))
                        .font(NotchTheme.Font.label)
                        .foregroundStyle(NotchTheme.textTertiary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: NotchTheme.Size.artworkSmall)

            seekSection

            transport
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { resetAnchor() }
        // Swift note: `.onChange(of:)` runs the closure whenever the value
        // changes, with the old and new values. The app reported a position:
        // restart the local clock from it and drop any pending scrub.
        .onChange(of: info.elapsed) { _, _ in
            resetAnchor()
            scrubFraction.value = nil
        }
        .onChange(of: info.title) { _, _ in
            resetAnchor()
            scrubFraction.value = nil
        }
        .task(id: info.isPlaying) {
            guard info.isPlaying else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                now.value = Date()
            }
        }
    }

    // MARK: Seek

    @ViewBuilder private var seekSection: some View {
        if let duration = info.duration, duration > 0 {
            VStack(spacing: NotchTheme.Spacing.s1) {
                SeekBar(
                    fraction: shownFraction(duration: duration),
                    onScrub: { scrubFraction.value = $0 },
                    onSeek: { fraction in
                        scrubFraction.value = fraction
                        NowPlayingService.current?.seek(to: fraction * duration)
                    }
                )
                HStack {
                    Text(clock(shownFraction(duration: duration) * duration))
                    Spacer(minLength: 0)
                    Text("-" + clock(duration - shownFraction(duration: duration) * duration))
                }
                .font(NotchTheme.Font.number)
                .foregroundStyle(NotchTheme.textTertiary)
            }
        } else {
            // Live streams and radio have no duration: keep the row so the
            // buttons below stay where they are for every track.
            Color.clear
                .frame(height: NotchTheme.Size.seekBar + NotchTheme.Spacing.s1 + NotchTheme.Size.calendarWeekdayRow)
        }
    }

    private func shownFraction(duration: Double) -> Double {
        if let scrub = scrubFraction.value { return scrub }
        return min(max(liveElapsed / duration, 0), 1)
    }

    /// The reported position plus the time that passed since, while playing.
    private var liveElapsed: Double {
        let advanced = info.isPlaying ? now.value.timeIntervalSince(anchorDate.value) : 0
        let elapsed = anchorElapsed.value + max(0, advanced)
        if let duration = info.duration { return min(elapsed, duration) }
        return elapsed
    }

    private func resetAnchor() {
        anchorElapsed.value = info.elapsed ?? 0
        anchorDate.value = Date()
        now.value = anchorDate.value
    }

    /// 3:07 or 1:02:45.
    private func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, secs) }
        return String(format: "%d:%02d", minutes, secs)
    }

    // MARK: Transport

    private var transport: some View {
        HStack(spacing: NotchTheme.Spacing.s4) {
            Button { NowPlayingService.current?.previous() } label: {
                Image(systemName: "backward.fill")
            }
            .buttonStyle(NotchIconButtonStyle())
            .help("Previous track")
            .accessibilityLabel("Previous track")

            Button { NowPlayingService.current?.playPause() } label: {
                Image(systemName: info.isPlaying ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(NotchIconButtonStyle(prominent: true, size: NotchTheme.Size.playButton))
            .help(info.isPlaying ? "Pause" : "Play")
            .accessibilityLabel(info.isPlaying ? "Pause" : "Play")

            Button { NowPlayingService.current?.next() } label: {
                Image(systemName: "forward.fill")
            }
            .buttonStyle(NotchIconButtonStyle())
            .help("Next track")
            .accessibilityLabel("Next track")
        }
        .frame(maxWidth: .infinity)
        .frame(height: NotchTheme.Size.playButton)
        .animation(NotchTheme.quick, value: info.isPlaying)
    }

    private func appName(_ app: NowPlayingInfo.App) -> String {
        switch app {
        case .music: return "Music"
        case .spotify: return "Spotify"
        case .other: return "Now playing"
        }
    }
}

/// A progress bar you can drag or click to move within the track. The track
/// thickens and shows a knob while the pointer is over it.
struct SeekBar: View {
    /// 0 to 1, what the bar shows right now.
    var fraction: Double
    /// Called while dragging with the fraction under the pointer.
    var onScrub: (Double) -> Void
    /// Called once when the drag or click ends.
    var onSeek: (Double) -> Void

    @StateObject private var hover = Local(false)
    @StateObject private var dragging = Local(false)

    private var active: Bool { hover.value || dragging.value }

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let trackHeight = active ? NotchTheme.Spacing.base * 1.5 : NotchTheme.Spacing.base
            let knob = NotchTheme.Spacing.s3

            ZStack(alignment: .leading) {
                Capsule().fill(NotchTheme.fill)
                    .frame(height: trackHeight)
                Capsule().fill(NotchTheme.accent)
                    .frame(width: max(trackHeight, width * fraction), height: trackHeight)
                Circle().fill(NotchTheme.accent)
                    .frame(width: knob, height: knob)
                    .offset(x: width * fraction - knob / 2)
                    .opacity(active ? 1 : 0)
            }
            .frame(width: width, height: proxy.size.height)
            .contentShape(Rectangle())
            // Swift note: a DragGesture with minimumDistance 0 also fires for a
            // plain click, so clicking anywhere on the bar seeks there too.
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        dragging.value = true
                        onScrub(clamp(value.location.x / width))
                    }
                    .onEnded { value in
                        dragging.value = false
                        onSeek(clamp(value.location.x / width))
                    }
            )
        }
        .frame(height: NotchTheme.Size.seekBar)
        .onHover { hover.value = $0 }
        .animation(NotchTheme.quick, value: active)
        .accessibilityLabel("Track position")
    }

    private func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}

/// The cover as a rounded square, or a music note on a tinted square when
/// there is no cover.
struct ArtworkView: View {
    var data: Data?
    var side: CGFloat

    var body: some View {
        // Swift note: `Group` adds no layout of its own, it just lets the two
        // branches share the modifiers below.
        Group {
            if let data, let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    NotchTheme.fill
                    Image(systemName: "music.note")
                        .font(side > NotchTheme.Size.thumbnail ? NotchTheme.Font.iconLarge : NotchTheme.Font.iconSmall)
                        .foregroundStyle(NotchTheme.textSecondary)
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: NotchTheme.Radius.thumbnail, style: .continuous))
    }
}

/// Four thin bars that bounce while playing and rest low when paused.
/// Each bar runs its own repeating animation at a different speed, which is
/// what makes it look staggered instead of marching in step.
struct EqualizerBars: View {
    var isPlaying: Bool

    /// Flips once on appear. The repeating animation keeps swinging between
    /// the two heights for as long as the view is on screen.
    @StateObject private var raised = Local(false)

    private static let count = 4
    /// Relative speeds, so the bars drift in and out of phase.
    private static let speeds: [Double] = [0.55, 0.8, 0.65, 0.9]
    /// Peak height per bar as a fraction of the tallest.
    private static let peaks: [CGFloat] = [0.7, 1.0, 0.55, 0.85]

    var body: some View {
        HStack(alignment: .bottom, spacing: NotchTheme.Spacing.s1) {
            ForEach(0..<Self.count, id: \.self) { index in
                Capsule()
                    .fill(NotchTheme.accent)
                    .frame(width: NotchTheme.Spacing.s1, height: height(for: index))
                    .animation(animation(for: index), value: raised.value)
            }
        }
        .frame(height: NotchTheme.Spacing.s4, alignment: .bottom)
        .onAppear {
            if isPlaying { raised.value = true }
        }
        .onChange(of: isPlaying) { _, playing in
            raised.value = playing
        }
        .animation(NotchTheme.quick, value: isPlaying)
        .accessibilityHidden(true)
    }

    private func height(for index: Int) -> CGFloat {
        let low = NotchTheme.Spacing.s1
        guard isPlaying, raised.value else { return low }
        return low + (NotchTheme.Spacing.s4 - low) * Self.peaks[index]
    }

    private func animation(for index: Int) -> Animation {
        guard isPlaying else { return NotchTheme.quick }
        return NotchTheme.quick
            .speed(Self.speeds[index])
            .repeatForever(autoreverses: true)
    }
}

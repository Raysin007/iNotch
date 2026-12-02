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

/// Artwork, title, artist and transport controls inside the open notch.
struct NowPlayingCard: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        NotchCard {
            Group {
                if let info = model.nowPlaying {
                    track(info)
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

    private func track(_ info: NowPlayingInfo) -> some View {
        VStack(alignment: .leading, spacing: NotchTheme.Spacing.s2) {
            HStack(alignment: .top, spacing: NotchTheme.Spacing.s3) {
                ArtworkView(data: info.artworkData, side: NotchTheme.Size.artwork)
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
                        .foregroundStyle(NotchTheme.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 0)

            if let fraction = progress(info) {
                NotchProgressBar(fraction: fraction)
            }

            HStack(spacing: NotchTheme.Spacing.s2) {
                Button { NowPlayingService.current?.previous() } label: {
                    Image(systemName: "backward.fill")
                }
                .buttonStyle(NotchIconButtonStyle())
                .accessibilityLabel("Previous track")

                Button { NowPlayingService.current?.playPause() } label: {
                    Image(systemName: info.isPlaying ? "pause.fill" : "play.fill")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(NotchIconButtonStyle())
                .accessibilityLabel(info.isPlaying ? "Pause" : "Play")

                Button { NowPlayingService.current?.next() } label: {
                    Image(systemName: "forward.fill")
                }
                .buttonStyle(NotchIconButtonStyle())
                .accessibilityLabel("Next track")
            }
            .frame(maxWidth: .infinity)
            .animation(NotchTheme.quick, value: info.isPlaying)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func progress(_ info: NowPlayingInfo) -> Double? {
        guard let duration = info.duration, duration > 0, let elapsed = info.elapsed else { return nil }
        return min(max(elapsed / duration, 0), 1)
    }

    private func appName(_ app: NowPlayingInfo.App) -> String {
        switch app {
        case .music: return "Music"
        case .spotify: return "Spotify"
        case .other: return "Now playing"
        }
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

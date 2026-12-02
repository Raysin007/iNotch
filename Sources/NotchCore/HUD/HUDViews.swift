import SwiftUI

/// Left wing while the HUD shows: the speaker or sun symbol for the level.
struct HUDCompactLeading: View {
    var hud: HUDState

    var body: some View {
        Image(systemName: hud.symbolName)
            .font(NotchTheme.Font.icon)
            .foregroundStyle(NotchTheme.textPrimary)
            // Swaps the symbol with a small cross fade instead of a hard cut
            // when the level crosses a threshold.
            .contentTransition(.symbolEffect(.replace))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.leading, NotchTheme.Spacing.s3)
            .animation(NotchTheme.quick, value: hud.symbolName)
            .accessibilityLabel(hud.kind == .volume ? "Volume" : "Brightness")
    }
}

/// Right wing while the HUD shows: a thin bar and the percent.
struct HUDCompactTrailing: View {
    var hud: HUDState

    private var percent: Int { Int((hud.level * 100).rounded()) }

    var body: some View {
        HStack(spacing: NotchTheme.Spacing.s2) {
            NotchProgressBar(
                fraction: hud.level,
                tint: hud.isMuted ? NotchTheme.textTertiary : NotchTheme.accent
            )
            .animation(NotchTheme.quick, value: hud.isMuted)

            Text("\(percent)%")
                .font(NotchTheme.Font.number)
                .foregroundStyle(hud.isMuted ? NotchTheme.textTertiary : NotchTheme.textPrimary)
                .lineLimit(1)
                .frame(width: NotchTheme.Spacing.s6 + NotchTheme.Spacing.s3, alignment: .trailing)
                .contentTransition(.numericText())
                .animation(NotchTheme.quick, value: percent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, NotchTheme.Spacing.s3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(percent) percent\(hud.isMuted ? ", muted" : "")")
    }
}

import NotchProtocol
import SwiftUI

/// Root view inside the panel. Draws the black notch shape and, depending on the
/// presentation, the compact wings, the alert banner or the open content.
struct NotchView: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        let presentation = model.presentation

        ZStack(alignment: .top) {
            NotchShape(topRadius: model.topRadius, bottomRadius: model.bottomRadius)
                .fill(NotchTheme.surface)
                .shadow(
                    color: presentation == .closed ? .clear : NotchTheme.shadow,
                    radius: 14,
                    y: 8
                )

            switch presentation {
            case .closed:
                EmptyView()

            case .compact:
                if let content = model.compactContent {
                    CompactWingsView(model: model, content: content)
                        .transition(.opacity)
                }

            case .alert:
                if let alert = model.alert {
                    ActivityAlertView(activity: alert)
                        .padding(.top, model.notchSize.height)
                        .padding(.horizontal, model.topRadius + NotchTheme.Spacing.s3)
                        .frame(width: model.alertSize.width, height: model.alertSize.height)
                        .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)))
                }

            case .open:
                OpenContentView(model: model)
                    // Keep content clear of the physical notch and the side curves.
                    .padding(.top, model.notchSize.height + NotchTheme.Spacing.s2)
                    .padding(.horizontal, model.topRadius + NotchTheme.Spacing.s3)
                    .padding(.bottom, NotchTheme.Spacing.s4)
                    .frame(width: model.openSize.width, height: model.openSize.height)
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
            }
        }
        .frame(width: model.currentSize.width, height: model.currentSize.height)
        .clipped(antialiased: false)
        // Pin to the top centre of the (larger) transparent panel.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(NotchTheme.spring, value: presentation)
        .animation(NotchTheme.spring, value: model.notchSize)
    }
}

/// The compact state: content to the left and right of the physical notch.
/// The middle stays empty because the real notch is there.
struct CompactWingsView: View {
    @ObservedObject var model: NotchViewModel
    var content: NotchViewModel.CompactContent

    var body: some View {
        HStack(spacing: 0) {
            leading
                .frame(width: NotchTheme.Size.wing, height: model.notchSize.height)
                .padding(.leading, NotchTheme.Size.ear)

            Spacer(minLength: model.notchSize.width)

            trailing
                .frame(width: NotchTheme.Size.wing, height: model.notchSize.height)
                .padding(.trailing, NotchTheme.Size.ear)
        }
        .frame(width: model.compactSize.width, height: model.compactSize.height)
    }

    @ViewBuilder private var leading: some View {
        switch content {
        case .hud(let hud): HUDCompactLeading(hud: hud)
        case .activity(let activity): ActivityCompactLeading(activity: activity)
        case .nowPlaying(let info): NowPlayingCompactLeading(info: info)
        }
    }

    @ViewBuilder private var trailing: some View {
        switch content {
        case .hud(let hud): HUDCompactTrailing(hud: hud)
        case .activity(let activity): ActivityCompactTrailing(activity: activity)
        case .nowPlaying(let info): NowPlayingCompactTrailing(info: info)
        }
    }
}

/// The expanded notch. Left: now playing. Right: activities and the next
/// calendar event. Bottom: the file shelf.
struct OpenContentView: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        VStack(spacing: NotchTheme.Spacing.s2) {
            HStack(alignment: .top, spacing: NotchTheme.Spacing.s2) {
                NowPlayingCard(model: model)
                    .frame(width: 200)

                VStack(spacing: NotchTheme.Spacing.s2) {
                    ActivitiesPanel(model: model)
                    CalendarRow(model: model)
                }
            }
            .frame(maxHeight: .infinity)

            ShelfStrip(model: model)
                .frame(height: NotchTheme.Size.thumbnail + 2 * NotchTheme.Spacing.s2)
        }
    }
}

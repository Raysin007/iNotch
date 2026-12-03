import NotchProtocol
import SwiftUI

/// Root view inside the panel. Draws the black notch shape and, depending on the
/// presentation, the compact wings, the alert banner or the open content.
struct NotchView: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        let presentation = model.presentation
        let shape = NotchShape(topRadius: model.topRadius, bottomRadius: model.bottomRadius)

        // The content sits in an overlay so it can never change the size of the
        // shape: the shape is sized only by the frame below, and the content is
        // clipped to it while the spring animates. The shadow is applied after
        // the clip so it still falls outside the shape.
        shape
            .fill(NotchTheme.surface)
            .overlay(alignment: .top) {
                content(for: presentation)
            }
            .frame(width: model.currentSize.width, height: model.currentSize.height, alignment: .top)
            .clipShape(shape)
            .shadow(
                color: presentation == .closed ? .clear : NotchTheme.shadow,
                radius: NotchTheme.Shadow.radius,
                y: NotchTheme.Shadow.yOffset
            )
            // Pin to the top centre of the (larger) transparent panel.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(NotchTheme.spring, value: presentation)
            .animation(NotchTheme.spring, value: model.notchSize)
    }

    /// Each presentation's content is laid out at that presentation's own size,
    /// top aligned, so it does not move while the shape grows around it.
    @ViewBuilder
    private func content(for presentation: NotchViewModel.Presentation) -> some View {
        switch presentation {
        case .closed:
            EmptyView()

        case .compact:
            if let content = model.compactContent {
                CompactWingsView(model: model, content: content)
                    .frame(width: model.compactSize.width, height: model.compactSize.height, alignment: .top)
                    .transition(.opacity)
            }

        case .alert:
            if let alert = model.alert {
                ActivityAlertView(activity: alert)
                    .padding(.top, model.notchSize.height)
                    .padding(.horizontal, model.topRadius + NotchTheme.Spacing.s3)
                    .padding(.bottom, NotchTheme.Spacing.s2)
                    .frame(width: model.alertSize.width, height: model.alertSize.height, alignment: .top)
                    .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)))
            }

        case .open:
            // Swift note: a ZStack is one real container, so the modifiers
            // below shape the open notch once. A Group would hand every
            // modifier to its child instead, so switching tabs ran the whole
            // open and close animation (icons included) on each switch.
            ZStack(alignment: .top) {
                switch model.openTab {
                case .home: OpenContentView(model: model).transition(.opacity)
                case .terminal: NotchTerminalPanel().transition(.opacity)
                case .monitor: MonitorPanel(model: model).transition(.opacity)
                case .clipboard: ClipboardPanel(model: model).transition(.opacity)
                }
            }
            // Keep content clear of the physical notch and the side curves.
            .padding(.top, model.notchSize.height + NotchTheme.Spacing.s2)
            .padding(.horizontal, model.topRadius + NotchTheme.Spacing.s3)
            .padding(.bottom, NotchTheme.Spacing.s4)
            .frame(width: model.openSize.width, height: model.openSize.height, alignment: .top)
            // The tabs sit in the menu bar strip, left of the physical notch.
            .overlay(alignment: .topLeading) {
                NotchTabBar(model: model)
                    .frame(height: model.notchSize.height)
                    .padding(.leading, model.topRadius + NotchTheme.Spacing.s3)
            }
            // Clipboard and battery mirror them on the right of the notch.
            .overlay(alignment: .topTrailing) {
                NotchTrailingBar(model: model)
                    .frame(height: model.notchSize.height)
                    .padding(.trailing, model.topRadius + NotchTheme.Spacing.s3)
            }
            .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
        }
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

/// The expanded notch. Left: now playing. Middle: activities with the next
/// event under them. Right: the month calendar. Bottom: the file shelf.
/// Every column has a fixed width or height, so nothing inside can move its
/// neighbours when its content changes.
struct OpenContentView: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        VStack(spacing: NotchTheme.Spacing.s2) {
            HStack(alignment: .top, spacing: NotchTheme.Spacing.s2) {
                NowPlayingCard(model: model)
                    .frame(width: NotchTheme.Size.mediaCardWidth)
                    .frame(maxHeight: .infinity)

                ActivitiesPanel(model: model)
                    .frame(maxHeight: .infinity)

                CalendarMonthView(model: model)
                    .frame(width: NotchTheme.Size.calendarWidth)
                    .frame(maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)

            if model.isShelfEnabled {
                ShelfStrip(model: model)
                    .frame(height: NotchTheme.Size.thumbnail + 2 * NotchTheme.Spacing.s2)
            }
        }
        // A file dropped anywhere on the open notch lands on the shelf, and a
        // drag hovering any part of it keeps the notch open.
        .modifier(ShelfDropTarget(model: model))
    }
}

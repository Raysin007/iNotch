import AppKit
import SwiftUI

/// Drop zone and thumbnails along the bottom of the open notch.
///
/// The core sizes this strip (`NotchTheme.Size.thumbnail` plus padding), so
/// the row scrolls sideways when more files are shelved than fit.
struct ShelfStrip: View {
    @ObservedObject var model: NotchViewModel

    /// The store to act on. The core builds this view with only the model, so
    /// by default the strip finds the running app's store through
    /// `ShelfStore.active`.
    var store: ShelfStore? = nil

    private var resolvedStore: ShelfStore? { store ?? ShelfStore.active }

    var body: some View {
        NotchCard(padding: NotchTheme.Spacing.s2) {
            Group {
                if let store = resolvedStore {
                    ShelfRow(model: model, store: store)
                } else {
                    ShelfEmptyHint()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay {
            // Stroke the card while a file is dragged over it. The brief asks
            // for a 2pt line, which is half the spacing base.
            RoundedRectangle(cornerRadius: NotchTheme.Radius.card, style: .continuous)
                .strokeBorder(NotchTheme.dropHighlight, lineWidth: NotchTheme.Spacing.base / 2)
                .opacity(model.isDragHovering ? 1 : 0)
        }
        .animation(NotchTheme.quick, value: model.isDragHovering)
        .modifier(ShelfDropTarget(model: model))
    }
}

/// The row of items plus the Clear button, or the empty hint.
private struct ShelfRow: View {
    @ObservedObject var model: NotchViewModel
    @ObservedObject var store: ShelfStore

    var body: some View {
        if model.shelfItems.isEmpty {
            ShelfEmptyHint()
        } else {
            HStack(spacing: NotchTheme.Spacing.s2) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: NotchTheme.Spacing.s2) {
                        ForEach(model.shelfItems) { item in
                            ShelfItemView(store: store, item: item)
                        }
                    }
                    // Room for the remove button that pokes out of the top corner.
                    .padding(.top, NotchTheme.Spacing.s1)
                    .padding(.trailing, NotchTheme.Spacing.s2)
                }

                Button("Clear") {
                    store.clear()
                }
                .buttonStyle(NotchButtonStyle())
                .help("Remove every file from the shelf")
            }
            .animation(NotchTheme.spring, value: model.shelfItems)
        }
    }
}

private struct ShelfEmptyHint: View {
    var body: some View {
        NotchHint(text: "Drop files here", symbol: "tray.and.arrow.down")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One thumbnail. Click opens the file, drag copies it out, hover shows remove.
private struct ShelfItemView: View {
    @ObservedObject var store: ShelfStore
    let item: ShelfItem

    @StateObject private var hover = Local(false)

    var body: some View {
        let image = store.image(for: item)
        let side = NotchTheme.Size.thumbnail

        ShelfDragSource(url: item.url, image: image, onClick: { store.open(item: item) }) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: NotchTheme.Radius.thumbnail, style: .continuous))
        }
        .frame(width: side, height: side)
        .overlay(alignment: .topTrailing) {
            Button {
                store.remove(id: item.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(NotchIconButtonStyle())
            .help("Remove from shelf")
            .opacity(hover.value ? 1 : 0)
            .offset(x: NotchTheme.Spacing.s2, y: -NotchTheme.Spacing.s2)
        }
        .help(item.name)
        .onHover { hover.value = $0 }
        .animation(NotchTheme.quick, value: hover.value)
        .onAppear { store.requestThumbnail(for: item) }
        .accessibilityLabel(Text(item.name))
    }
}

/// Makes a view accept dropped files and keeps the notch open while a drag
/// hovers it. Apply with `.modifier(ShelfDropTarget(model: model))`.
///
/// Swift note: a `ViewModifier` is a reusable wrapper around a view, like a
/// higher order component. `body(content:)` receives the wrapped view.
struct ShelfDropTarget: ViewModifier {
    let model: NotchViewModel
    private let store: ShelfStore?

    init(store: ShelfStore) {
        self.model = store.model
        self.store = store
    }

    /// Finds the running app's store at drop time through `ShelfStore.active`.
    init(model: NotchViewModel) {
        self.model = model
        self.store = nil
    }

    func body(content: Content) -> some View {
        content.dropDestination(for: URL.self) { urls, _ in
            guard model.isShelfEnabled else { return false }
            guard let store = store ?? ShelfStore.active else {
                NotchLog.error("shelf", "drop received but no shelf store is running")
                return false
            }
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            store.add(urls: files)
            return true
        } isTargeted: { targeted in
            if model.isDragHovering != targeted {
                model.isDragHovering = targeted
            }
        }
    }
}

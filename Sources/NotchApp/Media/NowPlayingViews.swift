import SwiftUI

/// STUB views for step 3. Each keeps its name and signature.

struct NowPlayingCompactLeading: View {
    var info: NowPlayingInfo
    var body: some View { EmptyView() }
}

struct NowPlayingCompactTrailing: View {
    var info: NowPlayingInfo
    var body: some View { EmptyView() }
}

/// Artwork, title, artist and transport controls inside the open notch.
struct NowPlayingCard: View {
    @ObservedObject var model: NotchViewModel
    var body: some View {
        NotchCard {
            NotchHint(text: "Nothing playing", symbol: "music.note")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

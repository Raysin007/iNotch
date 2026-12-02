import NotchProtocol
import SwiftUI

/// STUB views for step 2. Each keeps its name and signature.

/// Left wing while an activity runs: its icon or a progress ring.
struct ActivityCompactLeading: View {
    var activity: Activity
    var body: some View { EmptyView() }
}

/// Right wing while an activity runs: title and percent.
struct ActivityCompactTrailing: View {
    var activity: Activity
    var body: some View { EmptyView() }
}

/// Banner below the notch announcing a finished activity.
struct ActivityAlertView: View {
    var activity: Activity
    var body: some View { EmptyView() }
}

/// List of activities inside the open notch.
struct ActivitiesPanel: View {
    @ObservedObject var model: NotchViewModel
    var body: some View {
        NotchCard {
            NotchHint(text: "notch push \"Deploying\" --progress 40", symbol: "terminal")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

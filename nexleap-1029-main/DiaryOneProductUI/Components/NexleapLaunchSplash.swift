import SwiftUI

enum NexleapLaunchTiming {
    static let holdMilliseconds = 2_300
    static let fadeSeconds = 0.2
}

/// App-managed cold-launch cover. The real interface loads behind it; returning
/// from the background or a picker does not create another splash.
struct NexleapLaunchSplash: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 22) {
                NexleapWordmarkView(width: 212)
                    .environment(\.colorScheme, .dark)
                    // The supplied raster has an off-white surround. Remove
                    // its faint reversed rectangle on pure black without
                    // replacing or re-typesetting the approved wordmark.
                    .contrast(1.15)
                Text(verbatim: "Just Explore")
                    .font(.system(size: 15, weight: .medium))
                    .tracking(2.5)
                    .foregroundStyle(.white.opacity(0.88))
            }
            .accessibilityElement(children: .combine)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("launch.splash")
        .statusBarHidden()
    }
}

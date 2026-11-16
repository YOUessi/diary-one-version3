import SwiftUI

/// Original approved wordmark, not re-typeset. Only this monochrome brand
/// asset is reversed; photos, product renders and exports are never inverted.
struct NexleapWordmarkView: View {
    let width: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if colorScheme == .dark {
                logo.colorInvert().blendMode(.screen)
            } else {
                logo.blendMode(.multiply)
            }
        }
        .accessibilityLabel("Nexleap")
    }

    private var logo: some View {
        Image("NexleapWordmark")
            .resizable()
            .scaledToFit()
            .frame(width: width, height: width * 284 / 960)
    }
}

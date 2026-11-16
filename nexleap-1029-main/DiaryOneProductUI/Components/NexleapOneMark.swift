import SwiftUI
import UIKit
import CoreImage

/// Approved UI-DEV-055 option A artwork; never re-typeset the product wordmark.
struct NexleapOneMark: View {
    var width: CGFloat = 92
    var overPhoto = false
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        if let image = NexleapOneArtwork.white {
            Image(uiImage: image).resizable().renderingMode(.template).scaledToFit().frame(width: width)
                .foregroundStyle(overPhoto || colorScheme == .dark ? .white : Color.d1TextPrimary)
                .accessibilityLabel("Nexleap one")
        }
    }
}

@MainActor enum NexleapOneArtwork {
    /// The approved Figma raster contains a black mat behind Nexleap and an
    /// already-transparent suffix. Convert luminance to alpha without redrawing
    /// either glyph, so nested SwiftUI compositing never leaves the mat visible.
    static let white: UIImage? = {
        guard let source = UIImage(named: "NexleapOneMark", in: .main,
                                   compatibleWith: UITraitCollection(userInterfaceStyle: .dark)),
              let cgImage = source.cgImage else { return nil }
        let input = CIImage(cgImage: cgImage)
        let output = input.applyingFilter("CIMaskToAlpha")
        let context = CIContext(options: [.useSoftwareRenderer: true])
        guard let result = context.createCGImage(output, from: input.extent) else { return nil }
        return UIImage(cgImage: result, scale: source.scale, orientation: source.imageOrientation)
    }()
}

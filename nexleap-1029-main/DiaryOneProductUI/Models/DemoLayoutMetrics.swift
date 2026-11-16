import CoreGraphics

/// GeometryReader may briefly propose zero-sized containers during navigation
/// or presentation. Insets must not turn those proposals into negative frames.
enum DemoLayoutMetrics {
    static func available(_ dimension: CGFloat, subtracting inset: CGFloat = 0) -> CGFloat {
        guard dimension.isFinite, inset.isFinite else { return 0 }
        return max(0, dimension - inset)
    }

    static func portraitHeight(width: CGFloat, horizontalInsets: CGFloat) -> CGFloat {
        available(width, subtracting: horizontalInsets) * 4 / 3
    }

    static func viewerHeight(_ size: CGSize) -> CGFloat {
        min(available(size.height, subtracting: 160), portraitHeight(width: size.width, horizontalInsets: 32))
    }

    /// Fit the media rectangle itself, not just the video inside a wider black box.
    /// Preserves the full source framing for Recap and Captured by me.
    static func mediaSize(aspectRatio: CGFloat, within bounds: CGSize) -> CGSize {
        let ratio = aspectRatio.isFinite && aspectRatio > 0 ? aspectRatio : 9.0 / 16.0
        let width = available(bounds.width), height = available(bounds.height)
        guard width > 0, height > 0 else { return .zero }
        let fittedWidth = min(width, height * ratio)
        return CGSize(width: fittedWidth, height: fittedWidth / ratio)
    }
}

import SwiftUI
import UIKit

enum D1Spacing {
    static let micro: CGFloat = 4
    static let compact: CGFloat = 8
    static let small: CGFloat = 12
    static let content: CGFloat = 16
    static let screen: CGFloat = 20
    static let section: CGFloat = 24
    static let major: CGFloat = 28
    static let large: CGFloat = 32
    static let extraLarge: CGFloat = 40
    static let huge: CGFloat = 48
    static let navigation: CGFloat = 64
}

enum D1Radius {
    static let compact: CGFloat = 8
    static let media: CGFloat = 12
    static let sheet: CGFloat = 16
    static let full: CGFloat = 999
}

enum D1Metric {
    static let minimumTouchTarget: CGFloat = 44
    static let contentReferenceWidth: CGFloat = 353
    static let tabBarHeight: CGFloat = 64
}

extension Font {
    // UI-DEV-057: one native type scale. Scale with the user's text-size setting.
    private static func d1(_ size: CGFloat, _ weight: UIFont.Weight = .regular,
                           relativeTo style: UIFont.TextStyle = .body) -> Font {
        Font(UIFontMetrics(forTextStyle: style).scaledFont(for: .systemFont(ofSize: size, weight: weight)))
    }
    static var d1LargeTitle: Font { d1(30, .semibold, relativeTo: .largeTitle) }
    static var d1SectionTitle: Font { d1(18, .semibold, relativeTo: .headline) }
    static var d1ChapterTitle: Font { d1(26, .semibold, relativeTo: .title2) }
    static var d1Body: Font { d1(15) }
    static var d1BodyEmphasis: Font { d1(15, .medium) }
    static var d1Fragment: Font { d1(15) }
    static var d1Caption: Font { d1(12, relativeTo: .caption1) }
    static var d1CaptionEmphasis: Font { d1(12, .medium, relativeTo: .caption1) }
    static var d1Metadata: Font { d1(12, relativeTo: .caption1) }
    static var d1Action: Font { d1(15, .medium) }
    static var d1Settings: Font { d1(17) }
    static var d1Description: Font { d1(14) }
    static var d1CompactAction: Font { d1(14, .medium) }
    static var d1Timeline: Font { d1(16, .semibold) }
    static var d1CoverTitle: Font { d1(22, .semibold, relativeTo: .title2) }
}

enum D1Motion {
    static let standard = Animation.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.24)
    static let expand = Animation.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.28)
}

enum D1AccessibilityID {
    static let root = "product.root"
    static let diaryScreen = "screen.diary"
    static let memoryScreen = "screen.memory"
    static let deviceScreen = "screen.device"
    static let accountScreen = "screen.account"
    static let diarySearch = "diary.search"
    static let memorySearch = "memory.search"
    static let deviceSync = "device.sync"
    static let accountAvatar = "account.profile.avatar"

    static func tab(_ tab: ProductTab) -> String {
        "tab.\(tab.rawValue.lowercased())"
    }
}

private struct D1ScreenBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color.d1BackgroundBase.ignoresSafeArea())
            .foregroundStyle(Color.d1TextPrimary)
    }
}

extension View {
    func d1ScreenBackground() -> some View {
        modifier(D1ScreenBackground())
    }

    func d1MinimumTouchTarget() -> some View {
        frame(minWidth: D1Metric.minimumTouchTarget, minHeight: D1Metric.minimumTouchTarget)
            .contentShape(Rectangle())
    }
}

// A material overlay softens the original page only while a modal is active.
// It does not replace content or change its SwiftUI identity/scroll state.
extension View {
    func d1BackdropBlur(active: Bool) -> some View {
        overlay {
            if active {
                Rectangle().fill(.ultraThinMaterial)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

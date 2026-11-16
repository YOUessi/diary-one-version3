import SwiftUI

/// Child settings pages suppress the custom root bar without storing stale
/// appear/disappear flags when nested navigation changes.
struct D1HidesTabBarPreference: PreferenceKey {
    static var defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

/// A presented editor requests blur on its underlying navigation, not on the sheet.
struct D1ModalBackdropPreference: PreferenceKey {
    static var defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

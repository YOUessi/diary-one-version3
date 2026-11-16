#if DEBUG
import SwiftUI

/// Explicit opt-in preview route. It does not instantiate a pipeline/cloud model
/// or read the real user archive. Launching without a valid UUID uses the real UI.
struct APP117DevicePreviewHost: View {
    static var sessionID: String? {
        ProcessInfo.processInfo.environment["APP117_DEVICE_PREVIEW_SESSION"]
            .flatMap(UUID.init(uuidString:))?.uuidString
    }

    let sessionID: String
    @State private var controller = DevicePreviewController()
    @State private var displayPreferences: LocalDisplayPreferencesStore

    init(sessionID: String) {
        self.sessionID = sessionID
        let preferences = LocalDisplayPreferencesStore.live(storageNamespace: "APP117Preview-\(sessionID)")
        if ProcessInfo.processInfo.environment["APP117_PREVIEW_LANGUAGE"] == "zh-Hans" {
            _ = preferences.selectLanguage(.simplifiedChinese)
        }
        if ProcessInfo.processInfo.environment["APP117_PREVIEW_APPEARANCE"] == "dark" {
            _ = preferences.selectAppearance(.dark)
        }
        _displayPreferences = State(initialValue: preferences)
    }

    var body: some View {
        DiaryOneProductRootView(configuration: .init(
            dependencies: .archiveBacked(storageNamespace: "APP117Preview-\(sessionID)"),
            initialTab: .device, onProfileHold: nil, displayPreferences: displayPreferences))
            .environment(\.devicePreviewController, controller)
            .defaultAppStorage(UserDefaults(suiteName: "APP117Preview-\(sessionID)")!)
    }
}
#endif

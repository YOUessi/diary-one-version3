#if DEBUG
import SwiftUI

/// Explicit DEBUG-only fixture host. No photo access, upload or algorithm call.
@MainActor
struct APP118ImportStatusUITestHost: View {
    static var sessionID: String? {
        ProcessInfo.processInfo.environment["APP118_STATUS_UI_SESSION"]
            .flatMap(UUID.init(uuidString:))?.uuidString
    }

    let sessionID: String
    @State private var displayPreferences: LocalDisplayPreferencesStore
    @State private var showsDetails = false

    init(sessionID: String) {
        self.sessionID = sessionID
        let preferences = LocalDisplayPreferencesStore.live(storageNamespace: "APP118-\(sessionID)")
        if ProcessInfo.processInfo.environment["APP118_LANGUAGE"] == "zh" {
            preferences.selectLanguage(.simplifiedChinese)
        }
        if ProcessInfo.processInfo.environment["APP118_APPEARANCE"] == "dark" {
            preferences.selectAppearance(.dark)
        }
        _displayPreferences = State(initialValue: preferences)
    }

    private var status: LifeImportStatus? {
        switch ProcessInfo.processInfo.environment["APP118_STATUS"] {
        case "importing": .importing(completed: 2, total: 5)
        case "saved": .imported(count: 4, duplicates: 1)
        case "stored": .stored(count: 4)
        case "failed": .failed
        case "cancelled": .cancelled
        case "duplicates": .imported(count: 0, duplicates: 4)
        default: nil
        }
    }

    var body: some View {
        DiaryOneProductRootView(configuration: .archiveBacked(
            storageNamespace: "APP118-\(sessionID)",
            onImportMedia: { showsDetails = true }, displayPreferences: displayPreferences,
            localImportStatus: status))
        .sheet(isPresented: $showsDetails) {
            Text("Local import details test destination")
                .accessibilityIdentifier("app118.import.details")
        }
    }
}
#endif

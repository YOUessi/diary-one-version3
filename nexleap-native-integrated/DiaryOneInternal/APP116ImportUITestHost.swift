#if DEBUG
import SwiftUI

/// Isolated native UI test harness. No cloud controller or user library namespace.
@MainActor
struct APP116ImportUITestHost: View {
    static var sessionID: String? {
        ProcessInfo.processInfo.environment["APP116_IMPORT_UI_SESSION"]
            .flatMap(UUID.init(uuidString:))?.uuidString
    }

    let sessionID: String
    @State private var model: DiaryOneAppModel
    @State private var presented = false

    init(sessionID: String) {
        self.sessionID = sessionID
        _model = State(initialValue: .live(storageNamespace: "APP116UITest-\(sessionID)",
            preferencesSuiteName: "APP116UITest-\(sessionID)"))
    }

    var body: some View {
        DiaryOneProductRootView(configuration: DiaryOneProductUIConfiguration(
            dependencies: .archiveBacked(storageNamespace: "APP116UITest-\(sessionID)"),
            initialTab: .device, onProfileHold: nil,
            dataRefreshToken: model.productDataRevision,
            onImportMedia: { presented = true }))
        .task { await model.start() }
        .sheet(isPresented: $presented) {
            InternalMaterialImportView(model: model, blocksLibraryChanges: false, isChinese: true)
        }
    }
}
#endif

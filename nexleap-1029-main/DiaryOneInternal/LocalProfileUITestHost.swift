#if DEBUG
import SwiftUI

/// Internal-only, explicit UUID test session. Does not use the live profile or Photos library.
struct LocalProfileUITestHost: View {
    static var sessionID: UUID? {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-ui-testing"), let index = args.firstIndex(of: "-profile-test-session"),
              args.indices.contains(index + 1) else { return nil }
        return UUID(uuidString: args[index + 1])
    }
    let sessionID: UUID
    @State private var configuration: DiaryOneProductUIConfiguration?
    @State private var showingInternal = false

    var body: some View {
        Group {
            if let configuration { DiaryOneProductRootView(configuration: configuration) }
            else { Text("Preparing isolated profile test…") }
        }
        .task {
            guard configuration == nil else { return }
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("ProfileUITest-\(sessionID.uuidString)", isDirectory: true)
            let defaults = ProductDependencies.archiveBacked(storageNamespace: "ProfileUITestUnusedDefaults")
            let store = ProfileUITestStore(base: FileLocalProfileStore(rootURL: root.appendingPathComponent("LocalProfile")))
            configuration = DiaryOneProductUIConfiguration(dependencies: ProductDependencies(
                diaryRepository: defaults.diaryRepository, memoryRepository: defaults.memoryRepository,
                accountRepository: defaults.accountRepository, deviceGateway: defaults.deviceGateway,
                localProfileStore: store, searchScopeID: sessionID.uuidString
            ), initialTab: .account, onProfileHold: { showingInternal = true })
        }
        .sheet(isPresented: $showingInternal) {
            Text("Synthetic internal tools entry").accessibilityIdentifier("profile.test.internal")
        }
    }
}

private actor ProfileUITestStore: LocalProfileStore {
    let base: FileLocalProfileStore
    private var failLoad = ProcessInfo.processInfo.arguments.contains("-profile-fail-load")
    private var failSave = ProcessInfo.processInfo.arguments.contains("-profile-fail-save")
    init(base: FileLocalProfileStore) { self.base = base }
    func load() async throws -> LocalProfileSnapshot {
        if failLoad { failLoad = false; throw LocalProfileStoreError.inaccessible }
        return try await base.load()
    }
    func save(displayName: String, avatarJPEG: Data?, expectedVersion: Int) async throws -> LocalProfileSnapshot {
        if failSave { failSave = false; throw LocalProfileStoreError.inaccessible }
        return try await base.save(displayName: displayName, avatarJPEG: avatarJPEG, expectedVersion: expectedVersion)
    }
}
#endif

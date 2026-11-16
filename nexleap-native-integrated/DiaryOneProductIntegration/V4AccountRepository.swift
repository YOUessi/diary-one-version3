import Foundation

/// No sample identity or subscription claim is presented as account data.
struct V4AccountRepository: AccountRepository {
    let profile = AccountProfileVM(
        displayName: "Diary One", email: "", avatarInitial: "D",
        whatMatters: [], currentPlanLabel: "", languageLabel: "",
        appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    )
}

/// Override only the unsaved fixture default. Saved edits keep their exact
/// version so the underlying store retains its optimistic concurrency checks.
struct V4LocalProfileStore: LocalProfileStore {
    let underlying: any LocalProfileStore

    func load() async throws -> LocalProfileSnapshot {
        let saved = try await underlying.load()
        guard saved.version == 0 else { return saved }
        return LocalProfileSnapshot(version: 0, displayName: "Diary One", avatarJPEG: nil)
    }

    func save(displayName: String, avatarJPEG: Data?, expectedVersion: Int) async throws -> LocalProfileSnapshot {
        try await underlying.save(displayName: displayName, avatarJPEG: avatarJPEG, expectedVersion: expectedVersion)
    }
}

import Foundation
import Testing
@testable import DiaryOneInternal

@MainActor
struct APP116DisplayPreferencesTests {
    private func temporaryFile(_ name: String = "display.json") -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("APP116-\(UUID())")
            .appendingPathComponent(name)
    }

    @Test func freshSettingsAreEnglishLightWithoutCreatingARecord() {
        let file = temporaryFile()
        let store = LocalDisplayPreferencesStore(fileURL: file)
        #expect(store.snapshot == LocalDisplayPreferences())
        #expect(store.failure == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func selectedThemeAndLanguageRestoreTogetherBeforeFirstPresentation() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = LocalDisplayPreferencesStore(fileURL: file)
        #expect(store.selectAppearance(.dark))
        #expect(store.selectLanguage(.simplifiedChinese))
        let reopened = LocalDisplayPreferencesStore(fileURL: file)
        #expect(reopened.snapshot.appearance == .dark)
        #expect(reopened.snapshot.language == .simplifiedChinese)
        #expect(reopened.snapshot.language.locale.identifier == "zh-Hans")
        #expect(reopened.failure == nil)
        #expect(try file.deletingLastPathComponent().resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        #expect(Set(object.keys) == ["schemaVersion", "preferences"])
    }

    @Test func failedAtomicSaveRetainsOldThemeLanguageAndExactBytes() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let seed = LocalDisplayPreferencesStore(fileURL: file)
        #expect(seed.selectLanguage(.simplifiedChinese))
        let bytes = try Data(contentsOf: file)
        let failing = LocalDisplayPreferencesStore(fileURL: file) { _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        #expect(!failing.selectAppearance(.dark))
        #expect(failing.snapshot.appearance == .light)
        #expect(failing.snapshot.language == .simplifiedChinese)
        #expect(failing.failure == .save)
        #expect(failing.errorMessage == "无法保存此次更改，仍使用之前的设置。")
        #expect(try Data(contentsOf: file) == bytes)
        #expect(failing.reload())
        #expect(failing.failure == nil)
    }

    @Test func selectingCurrentChoiceHasNoWriteSideEffect() {
        var writes = 0
        let store = LocalDisplayPreferencesStore(fileURL: temporaryFile()) { _, _ in writes += 1 }
        #expect(store.selectAppearance(.light))
        #expect(store.selectLanguage(.english))
        #expect(writes == 0)
    }

    @Test(arguments: ["broken", "{\"schemaVersion\":2,\"preferences\":{\"appearance\":\"dark\",\"language\":\"en\"}}",
                     "{\"schemaVersion\":1,\"preferences\":{\"appearance\":\"system\",\"language\":\"en\"}}",
                     "{\"schemaVersion\":1,\"preferences\":{\"appearance\":\"light\",\"language\":\"fr\"}}"])
    func corruptOrFutureSettingsUseSafeDefaultsWithoutOverwriting(_ record: String) throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bytes = Data(record.utf8)
        try bytes.write(to: file)
        let store = LocalDisplayPreferencesStore(fileURL: file)
        #expect(store.snapshot == LocalDisplayPreferences())
        #expect(store.failure == .read)
        #expect(!store.selectAppearance(.dark))
        #expect(try Data(contentsOf: file) == bytes)
    }

    @Test func oversizedAndSymlinkRecordsAreNotFollowedOrOverwritten() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bytes = Data(repeating: 0x20, count: LocalDisplayPreferencesStore.maximumRecordBytes + 1)
        try bytes.write(to: file)
        let store = LocalDisplayPreferencesStore(fileURL: file)
        #expect(store.failure == .read)
        #expect(!store.selectLanguage(.simplifiedChinese))
        #expect(try Data(contentsOf: file) == bytes)
        let link = file.deletingLastPathComponent().appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        let linkedStore = LocalDisplayPreferencesStore(fileURL: link)
        #expect(linkedStore.failure == .read)
        #expect(!linkedStore.selectAppearance(.dark))
        #expect(try Data(contentsOf: file) == bytes)
    }

    @Test func independentLocalStoresPreserveChangesToTheOtherSetting() {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let first = LocalDisplayPreferencesStore(fileURL: file)
        let second = LocalDisplayPreferencesStore(fileURL: file)
        #expect(first.selectAppearance(.dark))
        #expect(second.selectLanguage(.simplifiedChinese))
        #expect(second.snapshot.appearance == .dark)
        #expect(first.reload())
        #expect(first.snapshot == second.snapshot)
    }

    @Test func namespacePathsAreIsolatedAndContainNoUserText() {
        let first = LocalDisplayPreferencesStore.live(storageNamespace: "APP116-a")
        let second = LocalDisplayPreferencesStore.live(storageNamespace: "APP116-b")
        #expect(first.accountPreferencesURL != second.accountPreferencesURL)
        #expect(!first.accountPreferencesURL.path.contains("APP116-a"))
    }

    @Test func localPreferencesExplicitSaveEditDeleteAndRelaunch() throws {
        let file = temporaryFile("preferences.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = LocalMemoryPreferencesStore(fileURL: file)
        #expect(store.items.isEmpty)
        var item = LocalMemoryPreference(id: UUID(), title: "Family 家人", statement: "Keep my own words 原文")
        #expect(store.upsert(item))
        #expect(LocalMemoryPreferencesStore(fileURL: file).items == [item])
        item.statement = "Updated exactly as typed"
        #expect(store.upsert(item))
        #expect(store.items.count == 1)
        #expect(store.items[0].statement == item.statement)
        #expect(store.delete(id: item.id))
        #expect(LocalMemoryPreferencesStore(fileURL: file).items.isEmpty)
    }

    @Test func preferenceSaveFailurePreservesRecordAndCallerDraft() throws {
        let file = temporaryFile("preferences.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let item = LocalMemoryPreference(id: UUID(), title: "Original", statement: "Keep")
        #expect(LocalMemoryPreferencesStore(fileURL: file).upsert(item))
        let bytes = try Data(contentsOf: file)
        let failing = LocalMemoryPreferencesStore(fileURL: file) { _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        let draft = LocalMemoryPreference(id: item.id, title: "Changed", statement: "Draft is not discarded")
        #expect(!failing.upsert(draft))
        #expect(failing.items == [item])
        #expect(draft.title == "Changed")
        #expect(try Data(contentsOf: file) == bytes)
    }

    @Test func futurePreferencesArePreservedRatherThanResetAndProfileFileIsUntouched() throws {
        let file = temporaryFile("preferences.json")
        let root = file.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let future = Data("{\"schemaVersion\":2,\"items\":[]}".utf8)
        try future.write(to: file)
        let profileFile = root.appendingPathComponent("profile.json")
        let originalProfile = Data("User-authored profile text 我的名字".utf8)
        try originalProfile.write(to: profileFile)
        let preferences = LocalMemoryPreferencesStore(fileURL: file)
        #expect(preferences.failed)
        #expect(!preferences.upsert(LocalMemoryPreference(id: UUID(), title: "New", statement: "Do not overwrite")))
        #expect(try Data(contentsOf: file) == future)
        let display = LocalDisplayPreferencesStore(fileURL: root.appendingPathComponent("display.json"))
        #expect(display.selectLanguage(.simplifiedChinese))
        #expect(display.selectAppearance(.dark))
        #expect(try Data(contentsOf: profileFile) == originalProfile)
    }
}

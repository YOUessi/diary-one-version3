import Foundation
import Testing
@testable import DiaryOneInternal

@MainActor
struct APP118NotificationPreferencesTests {
    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("APP118-Notification-\(UUID())")
            .appendingPathComponent("notification-preferences.json")
    }

    @Test func defaultsAreDormantAndReadingDoesNotCreateARecord() {
        let file = temporaryFile()
        let store = LocalNotificationPreferencesStore(fileURL: file)
        #expect(store.snapshot == LocalNotificationPreferences())
        #expect(store.failure == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func choicesPersistIndependentlyAndRemainLocal() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let first = LocalNotificationPreferencesStore(fileURL: file)
        let second = LocalNotificationPreferencesStore(fileURL: file)
        #expect(first.setMemoriesReady(true))
        #expect(second.setImportantDeviceAlerts(true))
        let reopened = LocalNotificationPreferencesStore(fileURL: file)
        #expect(reopened.snapshot.memoriesReady)
        #expect(reopened.snapshot.importantDeviceAlerts)
        #expect(reopened.setMemoriesReady(false))
        #expect(reopened.snapshot.importantDeviceAlerts)
        let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        #expect(Set(object.keys) == ["schemaVersion", "preferences"])
        let preferences = try #require(object["preferences"] as? [String: Any])
        #expect(Set(preferences.keys) == ["memoriesReady", "importantDeviceAlerts"])
        #expect(try file.deletingLastPathComponent().resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func failedSaveKeepsOldChoiceAndBytes() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        #expect(LocalNotificationPreferencesStore(fileURL: file).setMemoriesReady(true))
        let bytes = try Data(contentsOf: file)
        let failing = LocalNotificationPreferencesStore(fileURL: file) { _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        #expect(!failing.setMemoriesReady(false))
        #expect(failing.snapshot.memoriesReady)
        #expect(failing.failure == .save)
        #expect(try Data(contentsOf: file) == bytes)
        #expect(failing.reload())
        #expect(failing.failure == nil)
    }

    @Test(arguments: ["broken", "{\"schemaVersion\":2,\"preferences\":{\"memoriesReady\":true,\"importantDeviceAlerts\":false}}"])
    func corruptOrFutureRecordsAreNotOverwritten(_ content: String) throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bytes = Data(content.utf8)
        try bytes.write(to: file)
        let store = LocalNotificationPreferencesStore(fileURL: file)
        #expect(store.failure == .read)
        #expect(!store.setMemoriesReady(true))
        #expect(try Data(contentsOf: file) == bytes)
    }

    @Test func missingPersistenceDestinationCannotClaimSavedChoice() {
        let store = LocalNotificationPreferencesStore(fileURL: nil)
        #expect(!store.setMemoriesReady(true))
        #expect(!store.snapshot.memoriesReady)
        #expect(store.failure == .save)
    }

    @Test func oversizedRecordsAndSymlinksAreRejected() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bytes = Data(repeating: 0x20, count: LocalNotificationPreferencesStore.maximumRecordBytes + 1)
        try bytes.write(to: file)
        let store = LocalNotificationPreferencesStore(fileURL: file)
        #expect(store.failure == .read)
        #expect(!store.setMemoriesReady(true))
        let link = file.deletingLastPathComponent().appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        let linked = LocalNotificationPreferencesStore(fileURL: link)
        #expect(linked.failure == .read)
        #expect(!linked.setImportantDeviceAlerts(true))
        #expect(try Data(contentsOf: file) == bytes)
    }
}

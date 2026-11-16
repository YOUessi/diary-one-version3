import Foundation
import XCTest
@testable import DiaryOneInternal

@MainActor final class V4AccountPreferenceIsolationTests: XCTestCase {
    private func user(_ scope: String, initial: LocalDisplayPreferences? = nil) throws -> V4NativeUser {
        let client = try V4BFFClient(baseURL: XCTUnwrap(URL(string: "https://example.invalid")), vault: .init(account: "preference-test-" + scope))
        return V4NativeUser(scope: scope, client: client, initialDisplay: initial)
    }
    private func remove(_ scope: String) {
        try? FileManager.default.removeItem(at: DiaryOneStorageLocation.baseURL(storageNamespace: "DiaryOneNative-" + scope))
    }
    func testMemoryPreferencesAndNotificationsAreIsolatedAcrossAccountsAndReopen() throws {
        let a = UUID().uuidString, b = UUID().uuidString
        defer { remove(a); remove(b) }
        let first = try user(a), second = try user(b)
        XCTAssertNotEqual(first.displayPreferences.accountPreferencesURL, second.displayPreferences.accountPreferencesURL)
        let item = LocalMemoryPreference(id: UUID(), title: "家人", statement: "留下周末团聚的照片")
        XCTAssertTrue(LocalMemoryPreferencesStore(fileURL: first.displayPreferences.accountPreferencesURL).upsert(item))
        XCTAssertTrue(LocalNotificationPreferencesStore(fileURL: first.displayPreferences.notificationPreferencesURL).setMemoriesReady(true))
        XCTAssertTrue(LocalMemoryPreferencesStore(fileURL: second.displayPreferences.accountPreferencesURL).items.isEmpty)
        XCTAssertFalse(LocalNotificationPreferencesStore(fileURL: second.displayPreferences.notificationPreferencesURL).snapshot.memoriesReady)
        let reopened = try user(a)
        XCTAssertEqual(LocalMemoryPreferencesStore(fileURL: reopened.displayPreferences.accountPreferencesURL).items, [item])
        XCTAssertTrue(LocalNotificationPreferencesStore(fileURL: reopened.displayPreferences.notificationPreferencesURL).snapshot.memoriesReady)
    }
    func testNewAccountCanSeedDisplayChoicesWithoutOverwritingItsSavedChoices() throws {
        let scope = UUID().uuidString
        defer { remove(scope) }
        let initial = LocalDisplayPreferences(appearance: .dark, language: .simplifiedChinese)
        let first = try user(scope, initial: initial)
        XCTAssertEqual(first.displayPreferences.snapshot, initial)
        XCTAssertTrue(first.displayPreferences.selectLanguage(.english))
        let reopened = try user(scope, initial: initial)
        XCTAssertEqual(reopened.displayPreferences.snapshot.language, .english)
        XCTAssertEqual(reopened.displayPreferences.snapshot.appearance, .dark)
    }
    func testAccountSettingFilesRemainInsideItsOwnCleanupRoot() throws {
        let scope = UUID().uuidString
        defer { remove(scope) }
        let current = try user(scope)
        let root = DiaryOneStorageLocation.baseURL(storageNamespace: "DiaryOneNative-" + scope).standardizedFileURL.path + "/"
        XCTAssertTrue(current.displayPreferences.accountPreferencesURL.standardizedFileURL.path.hasPrefix(root))
        XCTAssertTrue(current.displayPreferences.notificationPreferencesURL.standardizedFileURL.path.hasPrefix(root))
        XCTAssertTrue(current.displayPreferences.selectLanguage(.simplifiedChinese))
        let file = URL(fileURLWithPath: root).appendingPathComponent("Preferences/display.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }
}

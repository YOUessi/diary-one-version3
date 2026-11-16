import CryptoKit
import Foundation
import Observation
import SwiftUI

enum D1AppLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    var id: String { rawValue }
    var locale: Locale { Locale(identifier: rawValue) }
    var nativeName: String { self == .english ? "English" : "简体中文" }
    func text(_ english: String, _ chinese: String) -> String {
        self == .english ? english : chinese
    }
}

enum D1AppAppearance: String, Codable, CaseIterable, Identifiable, Sendable {
    case light, dark
    var id: String { rawValue }
    var colorScheme: ColorScheme { self == .light ? .light : .dark }
    func title(in language: D1AppLanguage) -> String {
        self == .light ? language.text("Light", "浅色") : language.text("Dark", "深色")
    }
}

struct LocalDisplayPreferences: Codable, Equatable, Sendable {
    var appearance: D1AppAppearance = .light
    var language: D1AppLanguage = .english
}

/// App-only display settings. No media, user-authored text, network or algorithm state.
/// Root owns one stable instance. Changing these values must not recreate navigation/media.
@MainActor @Observable
final class LocalDisplayPreferencesStore {
    private struct Record: Codable {
        let schemaVersion: Int
        let preferences: LocalDisplayPreferences
    }

    enum Failure: Equatable { case read, save }
    private(set) var snapshot = LocalDisplayPreferences()
    private(set) var failure: Failure?
    private let fileURL: URL
    private let writeData: (Data, URL) throws -> Void
    static let maximumRecordBytes = 4_096

    var accountPreferencesURL: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("memory-preferences.json")
    }

    var notificationPreferencesURL: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("notification-preferences.json")
    }

    init(fileURL: URL, writeData: @escaping (Data, URL) throws -> Void = { data, url in
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }) {
        self.fileURL = fileURL
        self.writeData = writeData
        reload()
    }

    static func live(storageNamespace: String) -> LocalDisplayPreferencesStore {
        let digest = SHA256.hash(data: Data(storageNamespace.utf8))
            .map { String(format: "%02x", $0) }.joined()
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NexleapDisplayPreferences", isDirectory: true)
            .appendingPathComponent(digest, isDirectory: true)
        return LocalDisplayPreferencesStore(fileURL: root.appendingPathComponent("display.json"))
    }

    var errorMessage: String? {
        guard let failure else { return nil }
        switch failure {
        case .read:
            return snapshot.language.text(
                "Couldn’t read display settings. Your saved settings have not been changed.",
                "无法读取显示设置。已保存的设置未被更改。")
        case .save:
            return snapshot.language.text(
                "Couldn’t save this change. Your previous setting is still in use.",
                "无法保存此次更改，仍使用之前的设置。")
        }
    }

    func clearError() { failure = nil }

    @discardableResult func reload() -> Bool {
        do {
            snapshot = try read()
            failure = nil
            return true
        } catch {
            failure = .read
            return false
        }
    }

    @discardableResult func selectAppearance(_ appearance: D1AppAppearance) -> Bool {
        guard appearance != snapshot.appearance else { return true }
        return save { $0.appearance = appearance }
    }

    @discardableResult func selectLanguage(_ language: D1AppLanguage) -> Bool {
        guard language != snapshot.language else { return true }
        return save { $0.language = language }
    }

    private func save(_ mutate: (inout LocalDisplayPreferences) -> Void) -> Bool {
        do {
            // Reread before mutation: malformed/future records are never silently overwritten;
            // two MainActor stores cannot lose changes to the other display field.
            var next = try read()
            mutate(&next)
            var directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else {
                throw CocoaError(.fileWriteNoPermission)
            }
            var backup = URLResourceValues()
            backup.isExcludedFromBackup = true
            try directory.setResourceValues(backup)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(Record(schemaVersion: 1, preferences: next))
            try writeData(data, fileURL)
            snapshot = next
            failure = nil
            return true
        } catch {
            failure = .save
            return false
        }
    }

    private func read() throws -> LocalDisplayPreferences {
        guard fileURL.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let values: URLResourceValues
        do {
            values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            return LocalDisplayPreferences()
        }
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size <= Self.maximumRecordBytes else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: Self.maximumRecordBytes + 1) ?? Data()
        guard data.count <= Self.maximumRecordBytes else { throw CocoaError(.fileReadCorruptFile) }
        let record = try JSONDecoder().decode(Record.self, from: data)
        guard record.schemaVersion == 1 else { throw CocoaError(.fileReadCorruptFile) }
        return record.preferences
    }
}

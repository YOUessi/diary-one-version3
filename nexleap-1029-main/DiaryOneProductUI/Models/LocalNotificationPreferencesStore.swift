import Foundation
import Observation

struct LocalNotificationPreferences: Codable, Equatable, Sendable {
    var memoriesReady = false
    var importantDeviceAlerts = false
}

/// Dormant choices, not OS permission or delivery state. This store never asks
/// for permission, registers a device token, schedules notifications, or uploads.
@MainActor @Observable
final class LocalNotificationPreferencesStore {
    private struct Record: Codable {
        let schemaVersion: Int
        let preferences: LocalNotificationPreferences
    }

    enum Failure: Equatable { case read, save }
    private(set) var snapshot = LocalNotificationPreferences()
    private(set) var failure: Failure?
    private let fileURL: URL?
    private let writeData: (Data, URL) throws -> Void
    static let maximumRecordBytes = 4_096

    init(fileURL: URL?, writeData: @escaping (Data, URL) throws -> Void = { data, url in
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }) {
        self.fileURL = fileURL
        self.writeData = writeData
        reload()
    }

    @discardableResult func reload() -> Bool {
        do { snapshot = try read(); failure = nil; return true }
        catch { failure = .read; return false }
    }

    @discardableResult func setMemoriesReady(_ enabled: Bool) -> Bool {
        save { $0.memoriesReady = enabled }
    }

    @discardableResult func setImportantDeviceAlerts(_ enabled: Bool) -> Bool {
        save { $0.importantDeviceAlerts = enabled }
    }

    private func save(_ mutate: (inout LocalNotificationPreferences) -> Void) -> Bool {
        do {
            guard let fileURL else { throw CocoaError(.fileWriteUnknown) }
            // Reread before mutation: preserve the other field and never replace
            // corrupt/future records with apparently valid default values.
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
        } catch { failure = .save; return false }
    }

    private func read() throws -> LocalNotificationPreferences {
        guard let fileURL else { return LocalNotificationPreferences() }
        guard fileURL.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let values: URLResourceValues
        do {
            values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            return LocalNotificationPreferences()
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

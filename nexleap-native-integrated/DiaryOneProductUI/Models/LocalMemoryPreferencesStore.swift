import Foundation
import Observation

struct LocalMemoryPreference: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var title: String
    var statement: String
}

/// Local explicit-save preferences only. This record is not an algorithm request schema.
@MainActor @Observable
final class LocalMemoryPreferencesStore {
    private struct Record: Codable {
        var schemaVersion: Int
        var items: [LocalMemoryPreference]
        var interestIDs: [String]?
    }
    private(set) var items: [LocalMemoryPreference] = []
    private(set) var failed = false
    private(set) var selectedInterestIDs: Set<String> = []
    private let fileURL: URL?
    private let writeData: (Data, URL) throws -> Void
    static let maximumRecordBytes = 512 * 1_024

    init(fileURL: URL?, writeData: @escaping (Data, URL) throws -> Void = { data, url in
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }) {
        self.fileURL = fileURL
        self.writeData = writeData
        reload()
    }

    @discardableResult func reload() -> Bool {
        do {
            let record = try read()
            items = record.items
            selectedInterestIDs = Set(record.interestIDs ?? [])
            failed = false
            return true
        }
        catch { failed = true; return false }
    }

    @discardableResult func upsert(_ preference: LocalMemoryPreference) -> Bool {
        guard !preference.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !preference.statement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return mutate { record in
            if let index = record.items.firstIndex(where: { $0.id == preference.id }) { record.items[index] = preference }
            else { record.items.append(preference) }
        }
    }

    @discardableResult func delete(id: UUID) -> Bool {
        mutate { $0.items.removeAll { $0.id == id } }
    }

    @discardableResult func saveInterests(_ ids: Set<String>) -> Bool {
        guard ids.isSubset(of: NexleapInterest.validIDs) else { return false }
        return mutate { $0.schemaVersion = 2; $0.interestIDs = ids.sorted() }
    }

    private func mutate(_ action: (inout Record) -> Void) -> Bool {
        do {
            guard let fileURL else { throw CocoaError(.fileWriteUnknown) }
            var updated = try read()
            let priorVersion = updated.schemaVersion
            action(&updated)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(updated)
            guard data.count <= Self.maximumRecordBytes else { throw CocoaError(.fileWriteOutOfSpace) }
            var root = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let values = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else { throw CocoaError(.fileWriteNoPermission) }
            var backup = URLResourceValues()
            backup.isExcludedFromBackup = true
            try root.setResourceValues(backup)
            // Keep a one-time v1 restore point before adding interest IDs. Older builds
            // reject v2, so rolling back cannot silently erase the new selections.
            if priorVersion == 1 && updated.schemaVersion == 2 && FileManager.default.fileExists(atPath: fileURL.path) {
                let backup = fileURL.deletingPathExtension().appendingPathExtension("pre-1029-v1.json")
                if !FileManager.default.fileExists(atPath: backup.path) {
                    try FileManager.default.copyItem(at: fileURL, to: backup)
                }
            }
            try writeData(data, fileURL)
            items = updated.items
            selectedInterestIDs = Set(updated.interestIDs ?? [])
            failed = false
            return true
        } catch { failed = true; return false }
    }

    private func read() throws -> Record {
        guard let fileURL else { return Record(schemaVersion: 1, items: [], interestIDs: nil) }
        guard fileURL.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let values: URLResourceValues
        do { values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]) }
        catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError { return Record(schemaVersion: 1, items: [], interestIDs: nil) }
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size <= Self.maximumRecordBytes else { throw CocoaError(.fileReadCorruptFile) }
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: Self.maximumRecordBytes + 1) ?? Data()
        guard data.count <= Self.maximumRecordBytes else { throw CocoaError(.fileReadCorruptFile) }
        let record = try JSONDecoder().decode(Record.self, from: data)
        guard (record.schemaVersion == 1 && record.interestIDs == nil) ||
              (record.schemaVersion == 2 && record.interestIDs != nil) else { throw CocoaError(.fileReadCorruptFile) }
        guard Set(record.items.map(\.id)).count == record.items.count,
              Set(record.interestIDs ?? []).count == (record.interestIDs ?? []).count,
              Set(record.interestIDs ?? []).isSubset(of: NexleapInterest.validIDs),
              record.items.allSatisfy({
                  !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                  !$0.statement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return record
    }
}

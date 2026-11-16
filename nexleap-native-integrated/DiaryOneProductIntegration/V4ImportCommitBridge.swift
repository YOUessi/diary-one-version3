#if DIARY_ONE_INTERNAL
import Foundation

/// Travels with the selected media when FileRawAssetStore moves the draft.
/// Recovery joins this receipt to the committed ledger; an orphan batch alone
/// never authorizes generation. No original-media store changes are required.
enum V4ImportCommitBridge {
    static let filename = ".v4-cloud-import.json"
    private struct Entry: Codable {
        let id: UUID
        let hash: String
        let day: LocalDay
        let filename: String
    }
    private struct Receipt: Codable {
        let version: Int
        let scope: String
        let batch: UUID
        let entries: [Entry]
    }

    static func stageIfEnabled(_ assets: [PreparedRawAsset], workspace: RawAssetImportWorkspace) throws {
        guard Bundle.main.object(forInfoDictionaryKey: "DiaryOneCloudImportEnabled") as? Bool == true else { return }
        let drafts = workspace.directory.deletingLastPathComponent()
        let raw = drafts.deletingLastPathComponent()
        let base = raw.deletingLastPathComponent()
        let prefix = "DiaryOneNative-"
        guard drafts.lastPathComponent == "import-drafts", raw.lastPathComponent == "RawAssets",
              base.lastPathComponent.hasPrefix(prefix) else { return }
        let scope = String(base.lastPathComponent.dropFirst(prefix.count))
        guard UUID(uuidString: scope) != nil,
              base.standardizedFileURL == DiaryOneStorageLocation.baseURL(storageNamespace: prefix + scope).standardizedFileURL else { return }
        try stage(assets, workspace: workspace, scope: scope)
    }

    static func stage(_ assets: [PreparedRawAsset], workspace: RawAssetImportWorkspace, scope: String) throws {
        guard UUID(uuidString: scope) != nil, !assets.isEmpty,
              assets.count <= PhotoLibraryImportService.maximumItemCount,
              workspace.directory.lastPathComponent == workspace.id.uuidString,
              Set(assets.map(\.id)).count == assets.count,
              assets.allSatisfy({ safeFilename($0.stagedFilename) && validHash($0.contentSHA256) }) else {
            throw V4IntegrationError.invalidLocalMedia
        }
        try requireOrdinaryDirectory(workspace.directory)
        let receipt = Receipt(version: 1, scope: scope, batch: workspace.id,
            entries: assets.map { Entry(id: $0.id, hash: $0.contentSHA256, day: $0.localDay, filename: $0.stagedFilename) })
        let bytes = try JSONEncoder().encode(receipt)
        guard bytes.count <= 128 * 1024 else { throw V4IntegrationError.resourceLimit }
        try bytes.write(to: workspace.directory.appendingPathComponent(filename),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    @MainActor static func recover(rawRoot: URL, scope: String, assets: [RawAsset],
                                    registration: V4ImportRegistration) throws {
        guard UUID(uuidString: scope) != nil else { throw V4IntegrationError.unauthorized }
        // Enumerate ledger paths only. Historical batches without this marker,
        // uncommitted directories and local/demo imports are never registered.
        let groups = Dictionary(grouping: assets.filter { asset in
            let parts = asset.relativeMediaPath.split(separator: "/", omittingEmptySubsequences: false)
            return parts.count == 3 && parts[0] == "media-batches" && UUID(uuidString: String(parts[1])) != nil
                && safeFilename(String(parts[2]))
        }, by: { String($0.relativeMediaPath.split(separator: "/")[1]) })
        for batch in groups.keys.sorted() {
            guard let ledger = groups[batch] else { continue }
            let batches = rawRoot.appendingPathComponent("media-batches")
            let directory = batches.appendingPathComponent(batch)
            let file = directory.appendingPathComponent(filename)
            // Check ancestors before probing a marker through a possible symlink.
            try requireOrdinaryDirectory(rawRoot)
            try requireOrdinaryDirectory(batches)
            try requireOrdinaryDirectory(directory)
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            let info = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
            guard info.isSymbolicLink != true, info.isRegularFile == true,
                  (info.fileSize ?? Int.max) <= 128 * 1024 else { throw V4IntegrationError.invalidLocalMedia }
            let receipt = try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: file))
            guard receipt.scope == scope else { throw V4IntegrationError.unauthorized }
            guard receipt.version == 1, receipt.batch == UUID(uuidString: batch), !receipt.entries.isEmpty,
                  receipt.entries.count <= PhotoLibraryImportService.maximumItemCount,
                  Set(receipt.entries.map(\.id)).count == receipt.entries.count,
                  receipt.entries.allSatisfy({ safeFilename($0.filename) && validHash($0.hash) }) else {
                throw V4IntegrationError.invalidLocalMedia
            }
            let entries = Dictionary(uniqueKeysWithValues: receipt.entries.map { ($0.id, $0) })
            guard ledger.allSatisfy({ asset in
                guard let entry = entries[asset.id] else { return false }
                return entry.hash == asset.contentSHA256 && entry.day == asset.localDay
                    && asset.relativeMediaPath == "media-batches/\(batch)/\(entry.filename)"
            }) else { throw V4IntegrationError.invalidLocalMedia }
            // Duplicate candidates dropped at commit are absent from the ledger.
            // Deleted entries are not resurrected. Persist BEFORE removing marker.
            try registration.enqueue(ledger)
            // Cleanup failure must not prevent the already durable ticket from
            // draining. A later recovery replays this same accepted-ID receipt.
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func requireOrdinaryDirectory(_ url: URL) throws {
        let info = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        guard info.isSymbolicLink != true, info.isDirectory == true else { throw V4IntegrationError.invalidLocalMedia }
    }
    private static func safeFilename(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\") && name != filename
    }
    private static func validHash(_ hash: String) -> Bool {
        hash.count == 64 && hash.allSatisfy { "0123456789abcdef".contains($0) }
    }
}
#endif

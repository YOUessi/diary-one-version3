import Foundation

/// Keep the internal test importer out of the consumer presentation module.
extension LifeImportStatus {
    static func resolve(progress: RawAssetImportProgress?, outcome: MaterialImportOutcome?,
                        storedItemCount: Int) -> LifeImportStatus? {
        if let progress {
            return .importing(completed: max(0, min(progress.completed, progress.total)),
                              total: max(0, progress.total))
        }
        switch outcome {
        case .imported(let receipt):
            return .imported(count: receipt.importedAssets.count, duplicates: receipt.duplicateCount)
        case .failed: return .failed
        case .cancelled: return .cancelled
        case nil: return storedItemCount > 0 ? .stored(count: storedItemCount) : nil
        }
    }
}

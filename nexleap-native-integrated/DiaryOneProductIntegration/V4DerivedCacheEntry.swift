import Foundation

/// A derivative can be rebuilt; its corruption does not invalidate the source.
/// Existing non-regular entries are rejected without following or removing them.
struct V4DerivedCacheEntry: Codable {
    let version: Int
    let sourceHash: String
    let role: String
    let range: V4ClipRange
    let mediaHash: String

    static func cached(media: URL, receipt: URL, sourceHash: String,
                       role: String, range: V4ClipRange) throws -> URL? {
        do {
            guard try ordinaryOrMissing(media, maximum: 512 * 1024 * 1024),
                  try ordinaryOrMissing(receipt, maximum: 16 * 1024) else { return nil }
            let saved = try JSONDecoder().decode(Self.self, from: Data(contentsOf: receipt))
            guard saved.version == 2, saved.sourceHash == sourceHash, saved.role == role, saved.range == range,
                  saved.mediaHash == PinnedResearchSchema.digest(try Data(contentsOf: media, options: .mappedIfSafe)) else { return nil }
            return media
        }
        catch is DecodingError { return nil }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile { return nil }
    }

    /// Inspect both destinations before export, including orphaned entries.
    static func validateDestinations(media: URL, receipt: URL) throws {
        _ = try ordinaryOrMissing(media, maximum: 512 * 1024 * 1024)
        _ = try ordinaryOrMissing(receipt, maximum: 16 * 1024)
    }

    private static func ordinaryOrMissing(_ url: URL, maximum: Int) throws -> Bool {
        let info: URLResourceValues
        var fresh = url
        fresh.removeAllCachedResourceValues()
        do { info = try fresh.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return false }
        guard info.isSymbolicLink != true, info.isRegularFile == true else {
            throw V4IntegrationError.derivedMediaUnavailable
        }
        guard let size = info.fileSize else { throw V4IntegrationError.derivedMediaUnavailable }
        return size > 0 && size <= maximum
    }
}

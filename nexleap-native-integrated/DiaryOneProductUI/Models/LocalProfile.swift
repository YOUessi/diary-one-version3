import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A local presentation profile, not an authenticated account or an algorithm input.
struct LocalProfileSnapshot: Equatable, Sendable {
    let version: Int
    let displayName: String
    let avatarJPEG: Data?

    static let initial = LocalProfileSnapshot(version: 0, displayName: "Gordon", avatarJPEG: nil)
}

enum LocalProfileStoreError: Error, Equatable, Sendable {
    case invalidName, invalidAvatar, corrupt, unsupportedSchema, conflict, inaccessible
}

protocol LocalProfileStore: Sendable {
    func load() async throws -> LocalProfileSnapshot
    func save(displayName: String, avatarJPEG: Data?, expectedVersion: Int) async throws -> LocalProfileSnapshot
}

/// Resource limits, not product-facing character-count or cropping rules.
enum LocalProfileRules {
    static let maximumNameUTF8Bytes = 4 * 1_024
    static let maximumAvatarBytes = 512 * 1_024
    static let maximumAvatarDimension = 512

    static func validate(displayName: String, avatarJPEG: Data?) throws {
        guard displayName.utf8.count <= maximumNameUTF8Bytes,
              !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LocalProfileStoreError.invalidName
        }
        guard let avatarJPEG else { return }
        try validateAvatar(avatarJPEG)
    }

    /// The picker/renderer must supply normalized pixels with original metadata removed.
    /// Reject oversized geometry before asking ImageIO to decode image pixels.
    static func validateAvatar(_ data: Data) throws {
        guard data.count >= 4, data.count <= maximumAvatarBytes,
              data.prefix(2) == Data([0xff, 0xd8]), data.suffix(2) == Data([0xff, 0xd9]),
              let source = CGImageSourceCreateWithData(data as CFData,
                [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetType(source) == UTType.jpeg.identifier as CFString,
              CGImageSourceGetCount(source) == 1,
              CGImageSourceGetStatus(source) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...maximumAvatarDimension).contains(width),
              (1...maximumAvatarDimension).contains(height),
              let decoded = CGImageSourceCreateImageAtIndex(source, 0,
                [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
              decoded.width == width, decoded.height == height,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else {
            throw LocalProfileStoreError.invalidAvatar
        }
    }
}

/// Intentionally non-persistent previews and isolated tests only.
actor PreviewLocalProfileStore: LocalProfileStore {
    private var snapshot = LocalProfileSnapshot.initial

    func load() -> LocalProfileSnapshot { snapshot }

    func save(displayName: String, avatarJPEG: Data?, expectedVersion: Int) throws -> LocalProfileSnapshot {
        try LocalProfileRules.validate(displayName: displayName, avatarJPEG: avatarJPEG)
        guard expectedVersion >= 0, expectedVersion < Int.max, snapshot.version == expectedVersion else {
            throw LocalProfileStoreError.conflict
        }
        let next = LocalProfileSnapshot(version: expectedVersion + 1,
                                        displayName: displayName, avatarJPEG: avatarJPEG)
        snapshot = next
        return next
    }
}

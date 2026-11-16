import AVFoundation
import Foundation

/// Even a file URL can contain references to other files or servers. Only data
/// inside the explicitly imported container is eligible for detail playback.
enum LocalVideoAsset {
    static func make(_ url: URL) throws -> AVURLAsset {
        guard url.isFileURL else { throw LocalVideoError.unavailable }
        return AVURLAsset(url: url, options: [
            AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue
        ])
    }
}

import Foundation

/// Check known lower bounds before decoding images or running MobileCLIP.
/// This does not split a day or silently discard input to fit a cloud task.
enum V4UploadCapacity {
    static let maxAssets = 240, maxFrames = 512, maxWindows = 320
    static let maxFeatureBytes = 8 * 1_024 * 1_024
    static let maxEvidenceBytes = 112 * 1_024 * 1_024
    static func validate(_ assets: [RawAsset], editor: V4ChapterEditor = .product) throws {
        guard !assets.isEmpty, assets.count <= maxAssets else { throw V4IntegrationError.resourceLimit }
        var frames = 0, windows = 0
        for asset in assets {
            guard asset.fileSizeBytes > 0, asset.fileSizeBytes <= 512 * 1_024 * 1_024 else {
                throw V4IntegrationError.resourceLimit
            }
            if asset.kind == .photo { frames += 1; windows += 1 }
            else if let seconds = asset.durationSeconds, seconds.isFinite, seconds > 0,
                    seconds * 1000 < Double(Int.max) {
                let plan = try AppLibraryEvidenceBuilder.samplingPlan(mediaKind: .video,
                    durationMS: max(1, Int((seconds * 1000).rounded())))
                frames += plan.count; windows += plan.first?.windowCount ?? 1
            } else {
                // Unknown metadata can still be read by AVFoundation later.
                // Three is a lower bound, never an invented source duration.
                frames += 3
                windows += 1
            }
            guard frames <= editor.maxFrames, windows <= maxWindows else { throw V4IntegrationError.resourceLimit }
        }
    }
}

import AVFoundation
import ImageIO
import SwiftUI
import UIKit

enum LocalMediaThumbnailLoader {
    static func image(for media: DiaryMediaVM) async -> UIImage? {
        guard media.url.isFileURL, FileManager.default.isReadableFile(atPath: media.url.path) else { return nil }
        let task = Task.detached(priority: .utility) { () -> UIImage? in
            guard !Task.isCancelled else { return nil }
            switch media.kind {
            case .photo:
                let options = [kCGImageSourceShouldCache: false] as CFDictionary
                guard let source = CGImageSourceCreateWithURL(media.url as CFURL, options),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceShouldCacheImmediately: true,
                        kCGImageSourceThumbnailMaxPixelSize: 1_200
                      ] as CFDictionary), !Task.isCancelled else { return nil }
                return UIImage(cgImage: image)
            case .video:
                guard let asset = try? LocalVideoAsset.make(media.url) else { return nil }
                let generator = AVAssetImageGenerator(asset: asset)
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 1_200, height: 1_200)
                let time = CMTime(value: Int64(media.focusTimeMS ?? 0), timescale: 1000)
                if media.focusTimeMS != nil {
                    // The submitted PTS is millisecond-rounded; exclude neighbouring video frames.
                    let tolerance = CMTime(value: 1, timescale: 1000)
                    generator.requestedTimeToleranceBefore = tolerance
                    generator.requestedTimeToleranceAfter = tolerance
                }
                return await withTaskCancellationHandler {
                    guard let result = try? await generator.image(at: time), !Task.isCancelled else { return nil }
                    return UIImage(cgImage: result.image)
                } onCancel: { generator.cancelAllCGImageGeneration() }
            }
        }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }
}

/// Real results never fall back to illustrative fixture art.
struct LocalMediaThumbnail: View {
    let media: DiaryMediaVM?
    var unavailableLabel = "Media unavailable"
    @State private var image: UIImage?
    @State private var loading = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.d1BackgroundSubtle
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height).clipped()
                        .accessibilityHidden(true)
                } else if loading {
                    ProgressView().accessibilityLabel("Loading local media")
                } else if !unavailableLabel.isEmpty {
                    Text(unavailableLabel).font(.d1Body).foregroundStyle(Color.d1TextSecondary)
                        .multilineTextAlignment(.center).padding()
                }
            }
        }
        .clipped()
        // Visual clipping does not clip hit testing. A portrait poster must never
        // intercept the controls of another media item above or below its viewport.
        .contentShape(Rectangle())
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(image == nil && !loading ? unavailableLabel : media?.kind == .video ? "Video preview" : "Photo")
        .task(id: media) {
            image = nil
            guard let media else { loading = false; return }
            loading = true
            let loaded = await LocalMediaThumbnailLoader.image(for: media)
            guard !Task.isCancelled else { return }
            image = loaded
            loading = false
        }
        .onDisappear { image = nil }
    }
}

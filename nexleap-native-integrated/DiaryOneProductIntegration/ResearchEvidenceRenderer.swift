import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ResearchRenderedFrame: Sendable {
    let sample: AppLibraryEvidenceSample
    let timestampMS: Int?
    let jpeg: Data
}

struct ResearchRenderedAsset: Sendable {
    let width: Int
    let height: Int
    let durationMS: Int?
    let frames: [ResearchRenderedFrame]
}

enum ResearchEvidenceRenderer {
    static let width = 768, height = 1_024

    static func render(_ source: URL, kind: RawMediaKind,
                       revision: ResearchAlgorithmRevision = .r1) async throws -> ResearchRenderedAsset {
        try Task.checkCancellation()
        if kind == .photo {
            guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any],
                  let w = properties[kCGImagePropertyPixelWidth] as? Int,
                  let h = properties[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else {
                throw ResearchAdmissionError.invalid("unreadable original photo")
            }
            let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2_048,
                kCGImageSourceShouldCacheImmediately: true]
            guard let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, options as CFDictionary) else {
                throw ResearchAdmissionError.invalid("photo decode")
            }
            let frame = ResearchRenderedFrame(sample: try AppLibraryEvidenceBuilder.samplingPlan(mediaKind: .photo, durationMS: nil)[0],
                timestampMS: nil, jpeg: try normalize(image, revision: revision))
            return .init(width: (5...8).contains(orientation) ? h : w,
                         height: (5...8).contains(orientation) ? w : h, durationMS: nil, frames: [frame])
        }

        let video = AVURLAsset(url: source)
        let seconds = try await video.load(.duration).seconds
        guard seconds.isFinite, seconds > 0, seconds * 1_000 < Double(Int.max),
              let track = try await video.loadTracks(withMediaType: .video).first else {
            throw ResearchAdmissionError.invalid("unreadable original video")
        }
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let bounds = CGRect(origin: .zero, size: size).applying(transform)
        guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0,
              bounds.width < 100_000, bounds.height < 100_000 else { throw ResearchAdmissionError.invalid("video geometry") }
        let durationMS = max(1, Int((seconds * 1_000).rounded()))
        let plan = try AppLibraryEvidenceBuilder.samplingPlan(mediaKind: .video, durationMS: durationMS)
        let generator = AVAssetImageGenerator(asset: video)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 2_048, height: 2_048)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        defer { generator.cancelAllCGImageGeneration() }
        var frames: [ResearchRenderedFrame] = [], lastTimestamp = -1
        for sample in plan {
            try Task.checkCancellation()
            let requested = min(seconds * (sample.sourceFraction ?? 0.5), max(0, seconds - 0.001))
            let generated = try await generator.image(at: CMTime(seconds: requested, preferredTimescale: 60_000))
            try Task.checkCancellation()
            let actual = generated.actualTime.seconds
            guard actual.isFinite, actual >= 0, actual <= seconds else { throw ResearchAdmissionError.invalid("invalid decoded time") }
            let timestamp = Int((actual * 1_000).rounded())
            guard timestamp > lastTimestamp, timestamp <= durationMS else { throw ResearchAdmissionError.invalid("duplicate or out-of-range video frame") }
            lastTimestamp = timestamp
            frames.append(.init(sample: sample, timestampMS: timestamp, jpeg: try normalize(generated.image, revision: revision)))
        }
        return .init(width: Int(bounds.width.rounded()), height: Int(bounds.height.rounded()), durationMS: durationMS, frames: frames)
    }

    private static func normalize(_ image: CGImage, revision: ResearchAlgorithmRevision) throws -> Data {
        try Task.checkCancellation()
        let pixels: CGImage
        let destination: CGRect
        switch revision {
        case .r1:
            // Keep the original R1 crop and rounding unchanged. Old packages must
            // not silently acquire R2 pixels under their historical V03 identity.
            let target = CGFloat(width) / CGFloat(height)
            let aspect = CGFloat(image.width) / CGFloat(image.height)
            let crop: CGRect
            if aspect > target {
                let w = CGFloat(image.height) * target
                crop = CGRect(x: (CGFloat(image.width) - w) / 2, y: 0, width: w, height: CGFloat(image.height))
            } else {
                let h = CGFloat(image.width) / target
                crop = CGRect(x: 0, y: (CGFloat(image.height) - h) / 2, width: CGFloat(image.width), height: h)
            }
            guard let cropped = image.cropping(to: crop.integral) else {
                throw ResearchAdmissionError.invalid("frame rendering")
            }
            pixels = cropped
            destination = CGRect(x: 0, y: 0, width: width, height: height)
        case .r2:
            // Draw the COMPLETE orientation-corrected frame into a black canvas.
            // Equal scale on both axes preserves geometry, including edge content.
            // A metadata-only transform change would not satisfy the V04 contract.
            let scale = min(CGFloat(width) / CGFloat(image.width), CGFloat(height) / CGFloat(image.height))
            let fittedWidth = CGFloat(image.width) * scale
            let fittedHeight = CGFloat(image.height) * scale
            pixels = image
            destination = CGRect(x: (CGFloat(width) - fittedWidth) / 2,
                                 y: (CGFloat(height) - fittedHeight) / 2,
                                 width: fittedWidth, height: fittedHeight)
        }
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw ResearchAdmissionError.invalid("frame rendering")
        }
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.draw(pixels, in: destination)
        guard let normalized = context.makeImage() else { throw ResearchAdmissionError.invalid("frame rendering") }
        let data = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw ResearchAdmissionError.invalid("JPEG writer")
        }
        // Encode pixels only. No original filename, EXIF/GPS, date or library identifier is copied.
        CGImageDestinationAddImage(writer, normalized, [kCGImageDestinationLossyCompressionQuality: 0.84] as CFDictionary)
        guard CGImageDestinationFinalize(writer) else { throw ResearchAdmissionError.invalid("JPEG encoding") }
        let bytes = data as Data
        try validateJPEG(bytes)
        return bytes
    }

    static func validateJPEG(_ data: Data) throws {
        guard data.count >= 4, data.count <= 4 * 1_024 * 1_024, data.prefix(2) == Data([0xff, 0xd8]),
              data.suffix(2) == Data([0xff, 0xd9]),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) == UTType.jpeg.identifier as CFString,
              CGImageSourceGetCount(source) == 1,
              CGImageSourceGetStatus(source) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              properties[kCGImagePropertyPixelWidth] as? Int == width,
              properties[kCGImagePropertyPixelHeight] as? Int == height,
              properties[kCGImagePropertyGPSDictionary] == nil,
              properties[kCGImagePropertyIPTCDictionary] == nil,
              safeMetadata(properties),
              (properties[kCGImagePropertyOrientation] as? Int ?? 1) == 1,
              let decoded = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
              decoded.width == width, decoded.height == height,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else {
            throw ResearchAdmissionError.invalid("JPEG format, geometry or metadata")
        }
    }

    private static func safeMetadata(_ properties: [CFString: Any]) -> Bool {
        // ImageIO adds its own technical EXIF even when encoding bare pixels.
        // Permit those exact dimensions/color-space keys, never source EXIF.
        let allowed = Set([kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight,
            kCGImagePropertyColorModel, kCGImagePropertyDepth, kCGImagePropertyProfileName,
            kCGImagePropertyOrientation, kCGImagePropertyExifDictionary, kCGImagePropertyJFIFDictionary].map { $0 as String })
        guard Set(properties.keys.map { $0 as String }).isSubset(of: allowed) else { return false }
        if let exif = properties[kCGImagePropertyExifDictionary] as? [String: Any] {
            let technical = Set([kCGImagePropertyExifColorSpace, kCGImagePropertyExifPixelXDimension,
                                 kCGImagePropertyExifPixelYDimension].map { $0 as String })
            guard Set(exif.keys).isSubset(of: technical),
                  (exif[kCGImagePropertyExifColorSpace as String] as? Int ?? 1) == 1,
                  (exif[kCGImagePropertyExifPixelXDimension as String] as? Int ?? width) == width,
                  (exif[kCGImagePropertyExifPixelYDimension as String] as? Int ?? height) == height else { return false }
        }
        return true
    }
}

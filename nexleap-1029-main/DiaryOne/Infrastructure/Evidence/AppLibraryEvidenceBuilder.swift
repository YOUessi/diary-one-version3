import AVFoundation
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum AppLibraryEvidenceError: LocalizedError {
    case noAssets
    case unreadableMedia(String)
    case invalidVideoDuration(String)
    case renderFailed(String)
    case writeFailed(String)
    case invalidOriginalGeometry(String)

    var errorDescription: String? {
        switch self {
        case .noAssets:
            return "This day has no media to process."
        case let .unreadableMedia(filename):
            return "Diary One could not read \(filename)."
        case let .invalidVideoDuration(filename):
            return "The video \(filename) has no usable duration."
        case let .renderFailed(filename):
            return "Diary One could not create visual evidence from \(filename)."
        case let .writeFailed(filename):
            return "Diary One could not save evidence for \(filename)."
        case let .invalidOriginalGeometry(filename):
            return "Diary One could not verify the dimensions of \(filename)."
        }
    }
}

struct AppLibraryEvidenceSample: Equatable, Sendable {
    let windowIndex: Int
    let windowCount: Int
    let sampleRole: String
    let canonicalOffsetMS: Int
    let sourceFraction: Double?
}

actor AppLibraryEvidenceBuilder {
    static let pipelineVersion = "ios-app-library-evidence-v0.2"
    static let evidenceProfileVersion = "PHONE_TEST_DURATION_WINDOWS_V01"
    static let width = 768
    static let height = 1_024
    static let jpegQuality = 0.84
    static let canonicalOffsetsMS = [1_500, 4_500, 7_500]

    private let archiveRoot: URL
    private let rawAssetStore: FileRawAssetStore
    private let fileManager = FileManager()
    private let encoder: JSONEncoder
    private let decoder = JSONDecoder()

    init(archiveRoot: URL, rawAssetStore: FileRawAssetStore) {
        self.archiveRoot = archiveRoot
        self.rawAssetStore = rawAssetStore
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        self.encoder = encoder
    }

    static func live(rawAssetStore: FileRawAssetStore) throws -> AppLibraryEvidenceBuilder {
        let applicationSupport = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return AppLibraryEvidenceBuilder(
            archiveRoot: applicationSupport
                .appendingPathComponent("DiaryOne", isDirectory: true)
                .appendingPathComponent("EvidenceRuns", isDirectory: true),
            rawAssetStore: rawAssetStore
        )
    }

    func build(
        day: LocalDay,
        assets sourceAssets: [RawAsset],
        progress: (@Sendable (EvidenceBuildProgress) async -> Void)? = nil
    ) async throws -> AppLibraryEvidenceBundle {
        let assets = sourceAssets
            .filter { $0.localDay == day }
            .sorted {
                if $0.capturedAt != $1.capturedAt { return $0.capturedAt < $1.capturedAt }
                return $0.selectionOrder < $1.selectionOrder
            }
        guard !assets.isEmpty else { throw AppLibraryEvidenceError.noAssets }

        try prepareArchive()
        let runID = UUID()
        let draft = archiveRoot.appendingPathComponent(".draft-\(runID.uuidString)", isDirectory: true)
        let committed = archiveRoot.appendingPathComponent(runID.uuidString, isDirectory: true)
        try fileManager.createDirectory(at: draft, withIntermediateDirectories: true)

        let earliest = assets.map(\.capturedAt).min() ?? Date()
        var manifestAssets: [AppLibraryBundleManifest.Asset] = []
        manifestAssets.reserveCapacity(assets.count)
        await progress?(.init(completedAssets: 0, totalAssets: assets.count, phase: "Preparing on-device evidence"))

        do {
            for (index, asset) in assets.enumerated() {
                try Task.checkCancellation()
                await progress?(.init(
                    completedAssets: index,
                    totalAssets: assets.count,
                    phase: "Reading moment \(index + 1) of \(assets.count)"
                ))
                let sourceURL = try await rawAssetStore.mediaURL(for: asset)
                let assetDirectory = draft
                    .appendingPathComponent("frames", isDirectory: true)
                    .appendingPathComponent(asset.id.uuidString, isDirectory: true)
                try fileManager.createDirectory(at: assetDirectory, withIntermediateDirectories: true)
                let built = try await buildAsset(asset, sourceURL: sourceURL, outputDirectory: assetDirectory)
                manifestAssets.append(
                    AppLibraryBundleManifest.Asset(
                        assetID: asset.id.uuidString,
                        mediaKind: asset.kind.rawValue,
                        mediaSource: "PHONE_LIBRARY_DAY_TEST",
                        originalFileExtension: sourceURL.pathExtension.lowercased().isEmpty
                            ? "unknown"
                            : sourceURL.pathExtension.lowercased(),
                        captureTime: iso8601(asset.capturedAt),
                        timelineOffsetMS: max(0, Int(asset.capturedAt.timeIntervalSince(earliest) * 1_000)),
                        originalSHA256: asset.contentSHA256,
                        originalBytes: asset.fileSizeBytes,
                        originalWidth: built.originalWidth,
                        originalHeight: built.originalHeight,
                        originalDurationMS: built.originalDurationMS,
                        logicalAssetDurationMS: 9_000,
                        materializedVideo: false,
                        originalIncluded: false,
                        source: asset.source.rawValue,
                        captureTimeTrust: asset.captureTimeTrust.rawValue,
                        evidenceSamplingProfile: built.evidenceSamplingProfile,
                        evidenceWindowCount: built.evidenceWindowCount,
                        frames: built.frames
                    )
                )
                await progress?(.init(
                    completedAssets: index + 1,
                    totalAssets: assets.count,
                    phase: "Prepared moment \(index + 1) of \(assets.count)"
                ))
            }

            let timeZoneIdentifier = assets.first?.captureTimeZoneIdentifier ?? TimeZone.current.identifier
            let manifest = AppLibraryBundleManifest(
                bundleVersion: AppLibraryBundleManifest.version,
                researchOnly: true,
                session: .init(
                    sessionID: runID.uuidString,
                    exportedAt: iso8601(Date()),
                    timezone: timeZoneIdentifier,
                    localDay: day.rawValue
                ),
                device: .init(
                    deviceID: "photo-library-test-device",
                    hardwareRevision: "IPHONE_PHOTO_LIBRARY",
                    firmwareVersion: "NOT_APPLICABLE",
                    sdkVersion: Self.pipelineVersion
                ),
                normalization: .init(
                    width: Self.width,
                    height: Self.height,
                    orientation: "PORTRAIT",
                    aspectRatio: "3:4",
                    spatialTransform: "CENTER_CROP_ASPECT_FILL",
                    temporalTransform: Self.evidenceProfileVersion,
                    canonicalFrameOffsetsMS: Self.canonicalOffsetsMS,
                    evidenceProfileVersion: Self.evidenceProfileVersion,
                    jpegQuality: nil,
                    pipelineVersion: nil
                ),
                assets: manifestAssets
            )
            let manifestURL = draft.appendingPathComponent("bundle.json")
            try encoder.encode(manifest).write(to: manifestURL, options: .atomic)
            try fileManager.moveItem(at: draft, to: committed)
            await progress?(.init(
                completedAssets: assets.count,
                totalAssets: assets.count,
                phase: "On-device evidence ready"
            ))
            return AppLibraryEvidenceBundle(
                id: runID,
                day: day,
                createdAt: Date(),
                directory: committed,
                manifestURL: committed.appendingPathComponent("bundle.json"),
                manifest: manifest
            )
        } catch {
            try? fileManager.removeItem(at: draft)
            throw error
        }
    }

    func deleteEvidence(for day: LocalDay) throws -> Int {
        try prepareArchive()
        let children = try fileManager.contentsOfDirectory(
            at: archiveRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        var removedCount = 0
        for child in children {
            let isDirectory = try child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
            guard isDirectory, UUID(uuidString: child.lastPathComponent) != nil else { continue }

            let manifestURL = child.appendingPathComponent("bundle.json")
            guard
                let data = try? Data(contentsOf: manifestURL),
                let manifest = try? decoder.decode(AppLibraryBundleManifest.self, from: data),
                manifest.session.localDay == day.rawValue
            else {
                continue
            }

            try fileManager.removeItem(at: child)
            removedCount += 1
        }
        return removedCount
    }

    private struct BuiltAsset {
        let originalWidth: Int
        let originalHeight: Int
        let originalDurationMS: Int?
        let evidenceSamplingProfile: String
        let evidenceWindowCount: Int
        let frames: [AppLibraryBundleManifest.Frame]
    }

    static func samplingPlan(
        mediaKind: RawMediaKind,
        durationMS: Int?
    ) throws -> [AppLibraryEvidenceSample] {
        if mediaKind == .photo {
            return [AppLibraryEvidenceSample(
                windowIndex: 0,
                windowCount: 1,
                sampleRole: "PHOTO_REPRESENTATIVE",
                canonicalOffsetMS: 4_500,
                sourceFraction: nil
            )]
        }

        guard let durationMS, durationMS > 0 else {
            throw AppLibraryEvidenceError.invalidVideoDuration("video")
        }
        let windowCount: Int
        switch durationMS {
        case ...10_000: windowCount = 1
        case ...30_000: windowCount = 2
        case ...90_000: windowCount = 4
        default: windowCount = 6
        }
        let localSamples: [(role: String, offset: Int, fraction: Double)] = windowCount == 1
            ? [
                ("WINDOW_EARLY", 1_500, 1.0 / 6.0),
                ("WINDOW_MIDDLE", 4_500, 1.0 / 2.0),
                ("WINDOW_LATE", 7_500, 5.0 / 6.0)
            ]
            : [
                ("WINDOW_EARLY", 1_500, 1.0 / 6.0),
                ("WINDOW_LATE", 7_500, 5.0 / 6.0)
            ]
        return (0..<windowCount).flatMap { windowIndex in
            localSamples.map { sample in
                AppLibraryEvidenceSample(
                    windowIndex: windowIndex,
                    windowCount: windowCount,
                    sampleRole: sample.role,
                    canonicalOffsetMS: sample.offset,
                    sourceFraction: (Double(windowIndex) + sample.fraction) / Double(windowCount)
                )
            }
        }
    }

    private func buildAsset(
        _ asset: RawAsset,
        sourceURL: URL,
        outputDirectory: URL
    ) async throws -> BuiltAsset {
        switch asset.kind {
        case .photo:
            guard let sourceImage = orientedPhoto(at: sourceURL) else {
                throw AppLibraryEvidenceError.unreadableMedia(sourceURL.lastPathComponent)
            }
            guard let normalized = normalizedPortraitImage(sourceImage) else {
                throw AppLibraryEvidenceError.renderFailed(sourceURL.lastPathComponent)
            }
            let originalWidth = asset.pixelWidth ?? sourceImage.width
            let originalHeight = asset.pixelHeight ?? sourceImage.height
            guard originalWidth > 0, originalHeight > 0 else {
                throw AppLibraryEvidenceError.invalidOriginalGeometry(sourceURL.lastPathComponent)
            }
            let sample = try Self.samplingPlan(mediaKind: .photo, durationMS: nil)[0]
            let filename = "frame-w1-photo.jpg"
            let destination = outputDirectory.appendingPathComponent(filename)
            try writeJPEG(normalized, to: destination)
            let frame = try frameRecord(
                assetID: asset.id,
                sample: sample,
                sourceTimestampMS: nil,
                destination: destination
            )
            return BuiltAsset(
                originalWidth: originalWidth,
                originalHeight: originalHeight,
                originalDurationMS: nil,
                evidenceSamplingProfile: "PHOTO_SINGLE_FRAME",
                evidenceWindowCount: 1,
                frames: [frame]
            )

        case .video:
            let video = AVURLAsset(url: sourceURL)
            let duration = try await video.load(.duration).seconds
            guard duration.isFinite, duration > 0 else {
                throw AppLibraryEvidenceError.invalidVideoDuration(sourceURL.lastPathComponent)
            }
            let originalSize = try await videoSize(video)
            let originalWidth = asset.pixelWidth ?? originalSize.width
            let originalHeight = asset.pixelHeight ?? originalSize.height
            guard originalWidth > 0, originalHeight > 0 else {
                throw AppLibraryEvidenceError.invalidOriginalGeometry(sourceURL.lastPathComponent)
            }
            let generator = AVAssetImageGenerator(asset: video)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 2_048, height: 2_048)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            let durationMS = max(1, Int((duration * 1_000).rounded()))
            let plan = try Self.samplingPlan(mediaKind: .video, durationMS: durationMS)
            var frames: [AppLibraryBundleManifest.Frame] = []
            for (index, sample) in plan.enumerated() {
                try Task.checkCancellation()
                let requestedSeconds = min(
                    max(duration * (sample.sourceFraction ?? 0.5), 0),
                    max(duration - 0.001, 0)
                )
                let generated = try await generator.image(
                    at: CMTime(seconds: requestedSeconds, preferredTimescale: 600)
                )
                guard let normalized = normalizedPortraitImage(generated.image) else {
                    throw AppLibraryEvidenceError.renderFailed(sourceURL.lastPathComponent)
                }
                let filename = "frame-w\(sample.windowIndex + 1)-\(index + 1).jpg"
                let destination = outputDirectory.appendingPathComponent(filename)
                try writeJPEG(normalized, to: destination)
                let actualSeconds = generated.actualTime.seconds.isFinite
                    ? max(0, generated.actualTime.seconds)
                    : requestedSeconds
                frames.append(try frameRecord(
                    assetID: asset.id,
                    sample: sample,
                    sourceTimestampMS: Int(actualSeconds * 1_000),
                    destination: destination
                ))
            }
            let timestamps = frames.compactMap(\.sourceTimestampMS)
            guard timestamps == timestamps.sorted(), Set(timestamps).count == frames.count else {
                throw AppLibraryEvidenceError.renderFailed(sourceURL.lastPathComponent)
            }
            let windowCount = plan.first?.windowCount ?? 1
            return BuiltAsset(
                originalWidth: originalWidth,
                originalHeight: originalHeight,
                originalDurationMS: durationMS,
                evidenceSamplingProfile: windowCount == 1
                    ? "VIDEO_SINGLE_WINDOW_THREE"
                    : "VIDEO_MULTI_WINDOW_TWO_PER_WINDOW",
                evidenceWindowCount: windowCount,
                frames: frames
            )
        }
    }

    private func orientedPhoto(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2_048,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private func normalizedPortraitImage(_ source: CGImage) -> CGImage? {
        let targetAspect = CGFloat(Self.width) / CGFloat(Self.height)
        let sourceAspect = CGFloat(source.width) / CGFloat(source.height)
        let cropRect: CGRect
        if sourceAspect > targetAspect {
            let cropWidth = CGFloat(source.height) * targetAspect
            cropRect = CGRect(
                x: (CGFloat(source.width) - cropWidth) / 2,
                y: 0,
                width: cropWidth,
                height: CGFloat(source.height)
            )
        } else {
            let cropHeight = CGFloat(source.width) / targetAspect
            cropRect = CGRect(
                x: 0,
                y: (CGFloat(source.height) - cropHeight) / 2,
                width: CGFloat(source.width),
                height: cropHeight
            )
        }
        guard let cropped = source.cropping(to: cropRect.integral) else { return nil }
        guard let context = CGContext(
            data: nil,
            width: Self.width,
            height: Self.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: Self.width, height: Self.height))
        return context.makeImage()
    }

    private func videoSize(_ asset: AVURLAsset) async throws -> (width: Int, height: Int) {
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            return (0, 0)
        }
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let transformed = size.applying(transform)
        return (Int(abs(transformed.width).rounded()), Int(abs(transformed.height).rounded()))
    }

    private func writeJPEG(_ image: CGImage, to destination: URL) throws {
        guard let writer = CGImageDestinationCreateWithURL(
            destination as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw AppLibraryEvidenceError.writeFailed(destination.lastPathComponent)
        }
        CGImageDestinationAddImage(
            writer,
            image,
            [kCGImageDestinationLossyCompressionQuality: Self.jpegQuality] as CFDictionary
        )
        guard CGImageDestinationFinalize(writer) else {
            throw AppLibraryEvidenceError.writeFailed(destination.lastPathComponent)
        }
    }

    private func frameRecord(
        assetID: UUID,
        sample: AppLibraryEvidenceSample,
        sourceTimestampMS: Int?,
        destination: URL
    ) throws -> AppLibraryBundleManifest.Frame {
        let values = try destination.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values.fileSize else {
            throw AppLibraryEvidenceError.writeFailed(destination.lastPathComponent)
        }
        return AppLibraryBundleManifest.Frame(
            frameID: "\(assetID.uuidString)-w\(sample.windowIndex)-\(sample.sampleRole)-\(sample.canonicalOffsetMS)",
            windowIndex: sample.windowIndex,
            windowCount: sample.windowCount,
            sampleRole: sample.sampleRole,
            canonicalOffsetMS: sample.canonicalOffsetMS,
            sourceTimestampMS: sourceTimestampMS,
            relativePath: "frames/\(assetID.uuidString)/\(destination.lastPathComponent)",
            sha256: try sha256(destination),
            width: Self.width,
            height: Self.height,
            spatialTransform: "CENTER_CROP_ASPECT_FILL",
            byteCount: Int64(size)
        )
    }

    private func prepareArchive() throws {
        try fileManager.createDirectory(at: archiveRoot, withIntermediateDirectories: true)
        var mutable = archiveRoot
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutable.setResourceValues(values)
        let children = try fileManager.contentsOfDirectory(
            at: archiveRoot,
            includingPropertiesForKeys: nil,
            options: []
        )
        for child in children where child.lastPathComponent.hasPrefix(".draft-") {
            try? fileManager.removeItem(at: child)
        }
    }

    private func iso8601(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    private func sha256(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

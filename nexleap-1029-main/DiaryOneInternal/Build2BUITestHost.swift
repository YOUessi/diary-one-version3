#if DEBUG
import AVFoundation
import CryptoKit
import SwiftUI
import UIKit

/// Debug Internal target only, opt-in with two test launch flags and a validated UUID.
/// Generates its own media inside an isolated test directory; never imports Photos or calls APIs.
struct Build2BUITestHost: View {
    static var sessionID: UUID? {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-ui-testing"), let index = args.firstIndex(of: "-build2b-test-session"),
              args.indices.contains(index + 1) else { return nil }
        return UUID(uuidString: args[index + 1])
    }
    let sessionID: UUID
    @State private var configuration: DiaryOneProductUIConfiguration?
    @State private var errorMessage: String?
    var body: some View {
        Group {
            if let configuration { DiaryOneProductRootView(configuration: configuration) }
            else { Text(errorMessage ?? "Preparing synthetic test media…").accessibilityIdentifier("test.seedStatus") }
        }
        .task {
            guard configuration == nil else { return }
            do { configuration = try await makeConfiguration() }
            catch { errorMessage = "Synthetic test setup failed: \(error.localizedDescription)" }
        }
    }
    private func makeConfiguration() async throws -> DiaryOneProductUIConfiguration {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Build2BUITest-\(sessionID.uuidString)")
        let raw = FileRawAssetStore(rootURL: root.appendingPathComponent("RawAssets"))
        let archive = FileDiaryArchive(rootURL: root.appendingPathComponent("DiaryArchive"))
        let date = ISO8601DateFormatter().date(from: "2026-09-03T01:00:00Z")!
        let day = LocalDay(date: date, timeZone: TimeZone(secondsFromGMT: 0)!)
        if try await archive.snapshot().results.isEmpty {
            let workspace = try await raw.beginImport()
            var prepared: [PreparedRawAsset] = []
            let photo = UIGraphicsImageRenderer(size: CGSize(width: 640, height: 400)).image { context in
                UIColor(red: 0.73, green: 0.8, blue: 0.74, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: 0, width: 640, height: 400))
                UIColor(red: 0.29, green: 0.42, blue: 0.36, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: 270, width: 640, height: 130))
                ("SYNTHETIC TEST PHOTO" as NSString).draw(at: CGPoint(x: 24, y: 30), withAttributes: [
                    .font: UIFont.systemFont(ofSize: 26, weight: .medium), .foregroundColor: UIColor.black
                ])
            }
            try photo.jpegData(compressionQuality: 0.9)!.write(to: workspace.directory.appendingPathComponent("photo.jpg"))
            try await makeVideo(at: workspace.directory.appendingPathComponent("video.mp4"), width: 320, height: 180, seconds: 8)
            try await makeVideo(at: workspace.directory.appendingPathComponent("portrait.mp4"), width: 180, height: 320, seconds: 3)
            if ProcessInfo.processInfo.arguments.contains("-build2b-broken-media") {
                try Data("Synthetic corrupt media fixture".utf8)
                    .write(to: workspace.directory.appendingPathComponent("video.mp4"))
            }
            let ids = [
                UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!,
                UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!,
                UUID(uuidString: "CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC")!
            ]
            for (index, filename) in ["photo.jpg", "video.mp4", "portrait.mp4"].enumerated() {
                let bytes = try Data(contentsOf: workspace.directory.appendingPathComponent(filename))
                prepared.append(PreparedRawAsset(
                    id: ids[index], source: .photoLibraryTest, kind: index == 0 ? .photo : .video,
                    importedAt: date, capturedAt: date, captureTimeTrust: .embeddedMetadata,
                    captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0, localDay: day,
                    durationSeconds: nil, pixelWidth: nil, pixelHeight: nil,
                    fileSizeBytes: Int64(bytes.count),
                    contentSHA256: SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(),
                    selectionOrder: index, stagedFilename: filename
                ))
            }
            _ = try await raw.commitImport(prepared, from: workspace)
            let selected = ids.enumerated().map { index, id in
                DiarySelectedMedia(rawAssetID: id, sourceAssetID: id.uuidString, observationID: "synthetic",
                                   role: "SUPPORT", sourceMediaKind: index == 0 ? "PHOTO" : "VIDEO",
                                   previewFormat: "ORIGINAL", evidenceFrameIDs: [], qualityScore: 1, motifs: [])
            }
            let chapter = DiaryChapter(
                id: "test-chapter", title: "A test morning", story: "Synthetic media for interaction testing. This is not an algorithm quality result.",
                timeLabel: "Morning", tagIDs: ["Test"], momentIDs: [], heroMomentID: "",
                userNote: nil, heroAssetID: ids[0], selectedMedia: selected
            )
            let result = DiaryDayResult(id: "test-result", day: day, revisionID: "test-revision",
                                        pipelineVersion: "synthetic-ui-test-only", state: .chapterDay,
                                        moments: [], chapters: [chapter], ahas: [], acceptedAt: date)
            try await archive.appendResult(result, completing: DiaryPipelineRun(
                id: UUID(), day: day, mode: .localInteractionPreview, startedAt: date, updatedAt: date,
                phase: .ready, evidenceBundleID: nil, remoteJobID: nil, resultID: result.id, errorMessage: nil
            ))
        }
        if ProcessInfo.processInfo.arguments.contains("-build2b-broken-media"),
           let generatedPortrait = try await raw.snapshot().assets.first(where: { $0.id.uuidString == "CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC" }) {
            let generatedURL = try await raw.mediaURL(for: generatedPortrait)
            guard generatedURL.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/") else {
                throw CocoaError(.fileReadNoPermission)
            }
            // Deliberately remove only this test session's generated portrait,
            // retaining the ledger reference to exercise an actually missing file.
            if FileManager.default.fileExists(atPath: generatedURL.path) {
                try FileManager.default.removeItem(at: generatedURL)
            }
        }
        let defaults = ProductDependencies.archiveBacked(storageNamespace: "Build2BUITestUnusedDefaults")
        let realNotes = FileUserStoryStore(rootURL: root.appendingPathComponent("UserStories"))
        let noteStore: any UserStoryStore = UITestNoteStore(base: realNotes, arguments: ProcessInfo.processInfo.arguments)
        return DiaryOneProductUIConfiguration(
            dependencies: ProductDependencies(
                diaryRepository: ArchiveDiaryRepository(rawAssetStore: raw, diaryArchive: archive, fixedNow: date, timeZone: TimeZone(secondsFromGMT: 0)!),
                memoryRepository: defaults.memoryRepository, accountRepository: defaults.accountRepository,
                deviceGateway: defaults.deviceGateway,
                detailRepository: ArchiveMemoryDetailRepository(rawAssetStore: raw, diaryArchive: archive),
                userStoryStore: noteStore,
                searchSource: ArchiveChapterSearchSource(archive: archive, userStories: realNotes),
                searchService: UITestSearchService(arguments: ProcessInfo.processInfo.arguments),
                searchScopeID: sessionID.uuidString
            ), initialTab: .diary, onProfileHold: nil
        )
    }

    private func makeVideo(at url: URL, width: Int, height: Int, seconds: Int) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        let deadline = Date().addingTimeInterval(20)
        for frame in 0..<(seconds * 5) {
            while !input.isReadyForMoreMediaData {
                guard Date() < deadline, writer.status == .writing else { writer.cancelWriting(); throw CocoaError(.fileWriteUnknown) }
                try await Task.sleep(for: .milliseconds(5))
            }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32ARGB,
                                [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary, &buffer)
            guard let buffer else { writer.cancelWriting(); throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                       bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) {
                context.setFillColor(UIColor(red: 0.3, green: 0.42, blue: 0.50, alpha: 1).cgColor)
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                context.setFillColor(UIColor(red: 0.80, green: 0.67, blue: 0.44, alpha: 1).cgColor)
                context.fill(CGRect(x: frame * 4 % max(1, width - 30), y: height / 2, width: 30, height: 30))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 5)) else {
                writer.cancelWriting(); throw writer.error ?? CocoaError(.fileWriteUnknown)
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }
}

private actor UITestSearchService: ChapterSearchService {
    private var failFirst: Bool
    private let delayed: Bool
    init(arguments: [String]) {
        failFirst = arguments.contains("-search-fail-first")
        delayed = arguments.contains("-search-delayed")
    }
    func search(_ request: ChapterSearchRequest, in source: ChapterSearchSourceSnapshot) async throws -> ChapterSearchResponse {
        if delayed { try await Task.sleep(for: .seconds(3)) }
        if failFirst { failFirst = false; throw ChapterSearchServiceError.unavailable }
        return try await BasicChapterSearchService().search(request, in: source)
    }
}

private actor UITestNoteStore: UserStoryStore {
    let base: FileUserStoryStore
    var failLoad: Bool
    var failSave: Bool
    var failRemove: Bool
    init(base: FileUserStoryStore, arguments: [String]) {
        self.base = base
        failLoad = arguments.contains("-build2b-fail-note-load")
        failSave = arguments.contains("-build2b-fail-note-save")
        failRemove = arguments.contains("-build2b-fail-note-remove")
    }
    func load(for reference: MemoryReference) async throws -> UserStorySnapshot {
        if failLoad { failLoad = false; throw UserStoryStoreError.inaccessible }
        return try await base.load(for: reference)
    }
    func save(_ text: String, for reference: MemoryReference, expectedVersion: Int) async throws -> UserStorySnapshot {
        if failSave { failSave = false; throw UserStoryStoreError.inaccessible }
        return try await base.save(text, for: reference, expectedVersion: expectedVersion)
    }
    func remove(for reference: MemoryReference, expectedVersion: Int) async throws -> UserStorySnapshot {
        if failRemove { failRemove = false; throw UserStoryStoreError.inaccessible }
        return try await base.remove(for: reference, expectedVersion: expectedVersion)
    }
}
#endif

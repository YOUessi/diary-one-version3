import AVFoundation
import Foundation
import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import DiaryOneInternal

struct ResearchEvidencePackageTests {
    @Test func explicitOrderPrivacyGeometryAndOldLedgerArePreserved() async throws {
        let root = temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        let first = try await photo(store, seed: 0), second = try await photo(store, seed: 1, orientation: 6)
        let before = try Data(contentsOf: root.appendingPathComponent("library/raw-asset-ledger.json"))
        let builder = ResearchEvidencePackageBuilder(baseURL: root, store: store)
        let package = try await builder.build(selectedIDs: [second.id, first.id])
        let payload = try await package.checkedPayload(selectedIDs: [second.id, first.id], store: store)
        let json = try JSONDecoder().decode(ResearchJSONValue.self, from: payload.request.manifestData)
        let assets = try json.list("assets")
        #expect(try assets.map { try $0.text("asset_id") } == [second, first].map { "asset_" + $0.id.uuidString.lowercased() })
        #expect(try assets.map { try $0.integer("sequence_index") } == [0, 1])
        #expect(try assets[0].integer("original_width") == 200)
        #expect(try assets[0].integer("original_height") == 400)
        #expect(try assets[1].integer("original_width") == 400)
        #expect(try assets[1].required("frames").array?.first?.required("source_timestamp_ms") == .null)
        let wire = String(decoding: payload.request.manifestData, as: UTF8.self)
        for forbidden in ["capture_time", "local_day", "timeline_offset", "GPS", "latitude", "secret-library-id", "private-name", "source_display_name"] {
            #expect(!wire.contains(forbidden))
        }
        #expect(payload.parts.count == 3)
        #expect(payload.parts.first?.data == package.request.manifestData)
        for part in payload.parts.dropFirst() { try ResearchEvidenceRenderer.validateJPEG(part.data) }
        #expect(try Data(contentsOf: root.appendingPathComponent("library/raw-asset-ledger.json")) == before)
        #expect(try await store.snapshot().assets.count == 2)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("ResearchEvidenceV03").path).count == 1)
        let unchanged = try await store.mediaURL(for: second)
        #expect(PinnedResearchSchema.digest(try Data(contentsOf: unchanged)) == second.contentSHA256)
    }

    @Test(arguments: [1, 10, 11, 30, 31, 90, 91])
    func realVideoDecodeUsesDurationWindows(_ seconds: Int) async throws {
        let root = temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        let asset = try await video(store, seconds: seconds)
        let package = try await ResearchEvidencePackageBuilder(baseURL: root, store: store).build(selectedIDs: [asset.id])
        let payload = try await package.checkedPayload(selectedIDs: [asset.id], store: store)
        let json = try JSONDecoder().decode(ResearchJSONValue.self, from: payload.request.manifestData)
        let item = try #require(json.list("assets").first)
        let duration = try item.integer("original_duration_ms")
        #expect(abs(duration - seconds * 1_000) <= 1)
        let expectedCount = seconds <= 10 ? 3 : seconds <= 30 ? 4 : seconds <= 90 ? 8 : 12
        let frames = try item.list("frames")
        #expect(frames.count == expectedCount)
        let times = try frames.map { try $0.integer("source_timestamp_ms") }
        #expect(times == times.sorted())
        #expect(Set(times).count == expectedCount)
        #expect(times.allSatisfy { $0 >= 0 && $0 <= duration })
        #expect(payload.parts.count == expectedCount + 1)
    }

    @Test(arguments: [0, 1, 2, 3])
    func explicitSelectionAndBudgetsRejectBeforePublishing(_ option: Int) async throws {
        let root = temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        let asset = try await photo(store)
        let builder = ResearchEvidencePackageBuilder(baseURL: root, store: store)
        let ids = option == 0 ? [] : option == 1 ? [asset.id, asset.id] : option == 2 ? [UUID()] : [asset.id, UUID()]
        await #expect(throws: (any Error).self) { try await builder.build(selectedIDs: ids) }
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("ResearchEvidenceV03").path))
    }

    @Test(arguments: [0, 1, 2, 3])
    func boundedFailuresRemoveOnlyOwnDraft(_ option: Int) async throws {
        let root = temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        let asset = try await photo(store)
        let archive = root.appendingPathComponent("ResearchEvidenceV03")
        let other = archive.appendingPathComponent(".draft-other-owner")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        var budget = ResearchEvidenceBudget()
        if option == 0 { budget.maxOriginalBytes = 1 }
        if option == 1 { budget.maxPayloadBytes = 1 }
        if option == 2 { budget.maxFrames = 0 }
        let builder = ResearchEvidencePackageBuilder(baseURL: root, store: store, budget: budget)
        let task = Task {
            if option == 3 { withUnsafeCurrentTask { $0?.cancel() } }
            return try await builder.build(selectedIDs: [asset.id])
        }
        await #expect(throws: (any Error).self) { try await task.value }
        #expect(try FileManager.default.contentsOfDirectory(atPath: archive.path) == [".draft-other-owner"])
        #expect(try await store.snapshot().assets == [asset])
    }

    @Test(arguments: ["changed", "missing", "link", "parentLink", "hardLink", "decode"])
    func invalidOriginalsCannotProduceReadyPackage(_ mode: String) async throws {
        let root = temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        let asset = try await photo(store, unreadable: mode == "decode")
        let url = try await store.mediaURL(for: asset)
        if mode == "changed" { try Data("changed".utf8).write(to: url) }
        if mode == "missing" { try FileManager.default.removeItem(at: url) }
        if mode == "link" || mode == "hardLink" {
            let copy = root.appendingPathComponent("external.jpg")
            try FileManager.default.moveItem(at: url, to: copy)
            if mode == "link" { try FileManager.default.createSymbolicLink(at: url, withDestinationURL: copy) }
            else { try FileManager.default.linkItem(at: copy, to: url) }
        }
        if mode == "parentLink" {
            let parent = url.deletingLastPathComponent(), copy = root.appendingPathComponent("external-batch")
            try FileManager.default.moveItem(at: parent, to: copy)
            try FileManager.default.createSymbolicLink(at: parent, withDestinationURL: copy)
        }
        await #expect(throws: (any Error).self) {
            try await ResearchEvidencePackageBuilder(baseURL: root, store: store).build(selectedIDs: [asset.id])
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("ResearchEvidenceV03").path).isEmpty)
    }

    @Test(arguments: ["bytes", "missing", "manifest", "extra", "directory", "link", "rootLink", "hardLink"])
    func sendTimeRecheckRejectsChangedOrExtraneousPackage(_ mode: String) async throws {
        let root = temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        let asset = try await photo(store)
        let package = try await ResearchEvidencePackageBuilder(baseURL: root, store: store).build(selectedIDs: [asset.id])
        let original = try await package.checkedPayload(selectedIDs: [asset.id], store: store)
        let part = try #require(original.parts.last)
        let frame = package.directory.appendingPathComponent(part.relativePath)
        switch mode {
        case "bytes": try Data("changed".utf8).write(to: frame)
        case "missing": try FileManager.default.removeItem(at: frame)
        case "manifest": try (package.request.manifestData + Data([0x20])).write(to: package.directory.appendingPathComponent("bundle.json"))
        case "extra": try Data("never send this original".utf8).write(to: package.directory.appendingPathComponent(".original.jpg"))
        case "directory": try FileManager.default.createDirectory(at: package.directory.appendingPathComponent("extra"), withIntermediateDirectories: false)
        case "rootLink":
            let relocated = root.appendingPathComponent("relocated")
            try FileManager.default.moveItem(at: package.directory, to: relocated)
            try FileManager.default.createSymbolicLink(at: package.directory, withDestinationURL: relocated)
        default:
            let external = root.appendingPathComponent("external.jpg")
            try FileManager.default.moveItem(at: frame, to: external)
            if mode == "link" { try FileManager.default.createSymbolicLink(at: frame, withDestinationURL: external) }
            else { try FileManager.default.linkItem(at: external, to: frame) }
        }
        await #expect(throws: (any Error).self) { try await package.checkedPayload(selectedIDs: [asset.id], store: store) }
        // The already-read payload is a value: future transport need not reopen changed files.
        #expect(original.parts.last?.data == part.data)
    }

    @Test func removedOrChangedSelectionDoesNotRemainSendReady() async throws {
        let root = temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        let asset = try await photo(store)
        let package = try await ResearchEvidencePackageBuilder(baseURL: root, store: store).build(selectedIDs: [asset.id])
        _ = try await package.checkedPayload(selectedIDs: [asset.id], store: store)
        await #expect(throws: (any Error).self) { try await package.checkedPayload(selectedIDs: [UUID()], store: store) }
        _ = try await store.deleteAssets(for: asset.localDay)
        await #expect(throws: (any Error).self) { try await package.checkedPayload(selectedIDs: [asset.id], store: store) }
        #expect(FileManager.default.fileExists(atPath: package.directory.path))
    }

    @Test func concurrentBuildersDoNotSweepEachOthersDraftsOrOldPackages() async throws {
        let root = temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        let asset = try await photo(store)
        async let first = ResearchEvidencePackageBuilder(baseURL: root, store: store).build(selectedIDs: [asset.id])
        async let second = ResearchEvidencePackageBuilder(baseURL: root, store: store).build(selectedIDs: [asset.id])
        let (a, b) = try await (first, second)
        #expect(a.directory != b.directory)
        _ = try await a.checkedPayload(selectedIDs: [asset.id], store: store)
        _ = try await b.checkedPayload(selectedIDs: [asset.id], store: store)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("ResearchEvidenceV03").path).count == 2)
    }

    @Test func assetAndFrameBudgetsRejectExcessWithoutHalfPackage() async throws {
        let root = temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        let a = try await photo(store), b = try await video(store, seconds: 1)
        var budget = ResearchEvidenceBudget(); budget.maxAssets = 1
        await #expect(throws: (any Error).self) {
            try await ResearchEvidencePackageBuilder(baseURL: root, store: store, budget: budget).build(selectedIDs: [a.id, b.id])
        }
        budget.maxFrames = 2
        await #expect(throws: (any Error).self) {
            try await ResearchEvidencePackageBuilder(baseURL: root, store: store, budget: budget).build(selectedIDs: [b.id])
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("ResearchEvidenceV03").path).isEmpty)
    }

    @Test func failureAfterFirstAssetKeepsExistingPackageAndNeverPublishesHalfBatch() async throws {
        let root = temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        let first = try await photo(store), bad = try await photo(store, seed: 5, unreadable: true)
        let builder = ResearchEvidencePackageBuilder(baseURL: root, store: store)
        let old = try await builder.build(selectedIDs: [first.id])
        let oldPayload = try await old.checkedPayload(selectedIDs: [first.id], store: store)
        await #expect(throws: (any Error).self) { try await builder.build(selectedIDs: [first.id, bad.id]) }
        let after = try await old.checkedPayload(selectedIDs: [first.id], store: store)
        #expect(after.parts.map(\.data) == oldPayload.parts.map(\.data))
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("ResearchEvidenceV03").path) == [old.directory.lastPathComponent])
    }

    @Test func linkedArchiveRootIsRefusedWithoutWritingToItsTarget() async throws {
        let root = temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        let first = try await photo(store), target = root.appendingPathComponent("external")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("ResearchEvidenceV03"), withDestinationURL: target)
        await #expect(throws: (any Error).self) {
            try await ResearchEvidencePackageBuilder(baseURL: root, store: store).build(selectedIDs: [first.id])
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.path).isEmpty)
    }

    @Test func unreadableVideoAndNonLibrarySourceAreNotSilentlyReclassified() async throws {
        let root = temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        let workspace = try await store.beginImport(), data = Data("invalid-video".utf8)
        try data.write(to: workspace.directory.appendingPathComponent("invalid.mp4"))
        let bad = try await commit(store, workspace: workspace, data: data, name: "invalid.mp4", kind: .video)
        await #expect(throws: (any Error).self) {
            try await ResearchEvidencePackageBuilder(baseURL: root, store: store).build(selectedIDs: [bad.id])
        }
        let otherWorkspace = try await store.beginImport(), bytes = try await image(seed: 9, orientation: 1)
        try bytes.write(to: otherWorkspace.directory.appendingPathComponent("hardware.jpg"))
        let hardware = try await commit(store, workspace: otherWorkspace, data: bytes, name: "hardware.jpg", kind: .photo, source: .diaryOneAuto)
        await #expect(throws: (any Error).self) {
            try await ResearchEvidencePackageBuilder(baseURL: root, store: store).build(selectedIDs: [hardware.id])
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("ResearchEvidenceV03").path).isEmpty)
    }

    @Test(arguments: ["../escape", "/absolute", "frames//x", "frames/./x", "frames/../x", "frames/a%2fb", "frames/a:b", "frames/a\\b", "frames/a\0b"])
    func unsafePathsAreRejected(_ path: String) {
        #expect(throws: (any Error).self) { try ResearchEvidenceIO.components(path) }
    }

    @Test func wrongImageTypeSizeAndSensitiveMetadataAreRejected() async throws {
        let photo = try await image(seed: 0, orientation: 1)
        #expect(throws: (any Error).self) { try ResearchEvidenceRenderer.validateJPEG(photo) }
        #expect(throws: (any Error).self) { try ResearchEvidenceRenderer.validateJPEG(Data("not a JPEG".utf8)) }
        let marked = try await image(seed: 1, orientation: 1, width: 768, height: 1_024)
        #expect(throws: (any Error).self) { try ResearchEvidenceRenderer.validateJPEG(marked) }
    }

    private func temporary() -> URL {
        FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("ResearchPackageTests-" + UUID().uuidString)
    }

    private func photo(_ store: FileRawAssetStore, seed: Int = 0, orientation: Int = 1, unreadable: Bool = false) async throws -> RawAsset {
        let workspace = try await store.beginImport()
        let data = unreadable ? Data("not decodable".utf8) : try await image(seed: seed, orientation: orientation)
        let name = "private-name-\(seed).jpg"
        try data.write(to: workspace.directory.appendingPathComponent(name))
        return try await commit(store, workspace: workspace, data: data, name: name, kind: .photo, seed: seed)
    }

    private func video(_ store: FileRawAssetStore, seconds: Int) async throws -> RawAsset {
        let workspace = try await store.beginImport()
        let name = "private-video.mp4", url = workspace.directory.appendingPathComponent(name)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video,
            outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 160, AVVideoHeightKey: 120])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
            sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                                         kCVPixelBufferWidthKey as String: 160, kCVPixelBufferHeightKey as String: 120])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ResearchAdmissionError.inaccessible }
        writer.startSession(atSourceTime: .zero)
        for index in 0..<(seconds * 10) {
            while !input.isReadyForMoreMediaData { try Task.checkCancellation(); await Task.yield() }
            let pool = try #require(adaptor.pixelBufferPool)
            var buffer: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                  let buffer else { throw ResearchAdmissionError.inaccessible }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer) { memset(base, Int32(index % 255), CVPixelBufferGetDataSize(buffer)) }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(index), timescale: 10)) else {
                throw writer.error ?? ResearchAdmissionError.inaccessible
            }
        }
        writer.endSession(atSourceTime: CMTime(value: Int64(seconds), timescale: 1))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ResearchAdmissionError.inaccessible }
        let bytes = try Data(contentsOf: url)
        return try await commit(store, workspace: workspace, data: bytes, name: name, kind: .video)
    }

    private func commit(_ store: FileRawAssetStore, workspace: RawAssetImportWorkspace, data: Data,
                        name: String, kind: RawMediaKind, seed: Int = 0, source: RawAssetSource = .photoLibraryTest) async throws -> RawAsset {
        let date = Date(timeIntervalSince1970: 1_700_000_000 - Double(seed))
        let prepared = PreparedRawAsset(id: UUID(), source: source, kind: kind, importedAt: date, capturedAt: date,
            captureTimeTrust: .photoLibraryAsset, captureTimeZoneIdentifier: "Asia/Shanghai", captureUTCOffsetMinutes: 480,
            sourceAssetIdentifier: "secret-library-id", location: .init(latitude: 31, longitude: 121, altitudeMeters: nil,
                horizontalAccuracyMeters: nil, source: .photoLibraryAsset), localDay: LocalDay(date: date, timeZone: .gmt),
            durationSeconds: nil, pixelWidth: 1, pixelHeight: 1, fileSizeBytes: Int64(data.count),
            contentSHA256: PinnedResearchSchema.digest(data), selectionOrder: seed, stagedFilename: name)
        let receipt = try await store.commitImport([prepared], from: workspace)
        return try #require(receipt.importedAssets.first)
    }

    @MainActor
    private func image(seed: Int, orientation: Int, width: Int = 400, height: Int = 200) throws -> Data {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { ctx in
            UIColor(red: CGFloat(seed + 1) / 10, green: 0.4, blue: 0.6, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            UIColor.red.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: width / 4, height: height))
        }
        let pixels = try #require(image.cgImage), data = NSMutableData()
        let writer = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(writer, pixels, [kCGImagePropertyOrientation: orientation,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 31.0, kCGImagePropertyGPSLongitude: 121.0],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2020:01:02 03:04:05"]] as CFDictionary)
        guard CGImageDestinationFinalize(writer) else { throw ResearchAdmissionError.inaccessible }
        return data as Data
    }
}

import AVFoundation
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import DiaryOneInternal

/// All media in this suite are generated in an isolated temporary directory.
/// Pixel checks prove V04 actually retains the complete frame, not just its label.
struct R2EvidencePackageTests {
    @Test func syntheticSourceJPEGHasKnownTopOriginEdgesBeforeRendering() throws {
        // Source-only oracle: decode the encoded JPEG directly, without calling
        // ResearchEvidenceRenderer or applying an ImageIO orientation transform.
        // This establishes the fixture's real scanline order independently of
        // the pipeline whose eight EXIF transformations are checked below.
        let bytes = try markedImage(width: 768, height: 1_024, orientation: 1)
        let source = try #require(CGImageSourceCreateWithData(bytes as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyOrientation] as? Int == 1)
        let pixels = try Pixels(bytes)
        #expect(orderedEdgeColors(pixels, width: 768, height: 1_024) == ["red", "green", "blue", "yellow"])
        #expect(pixels.color(x: 384, y: 512) == "white")
    }

    @Test(arguments: ["portrait", "landscape", "square", "wide", "tall", "canvas"])
    func fullFrameEdgesAndBlackBarsSurvive(_ shape: String) async throws {
        let size: (Int, Int)
        switch shape {
        case "portrait": size = (400, 800)
        case "landscape": size = (800, 400)
        case "square": size = (400, 400)
        case "wide": size = (4_096, 128)
        case "tall": size = (128, 4_096)
        default: size = (768, 1_024)
        }
        let root = try temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("synthetic-markers.jpg")
        try markedImage(width: size.0, height: size.1).write(to: url)
        let rendered = try await ResearchEvidenceRenderer.render(url, kind: .photo, revision: .r2)
        #expect(rendered.width == size.0)
        #expect(rendered.height == size.1)
        #expect(rendered.durationMS == nil)
        #expect(rendered.frames.count == 1)
        let frame = try #require(rendered.frames.first)
        #expect(frame.timestampMS == nil)
        #expect(frame.sample.sampleRole == "PHOTO_REPRESENTATIVE")
        try ResearchEvidenceRenderer.validateJPEG(frame.jpeg)
        let pixels = try Pixels(frame.jpeg)
        let edges = edgeColors(pixels, width: size.0, height: size.1)
        #expect(edges.horizontal == Set(["red", "green"]))
        #expect(edges.vertical == Set(["blue", "yellow"]))
        checkBars(pixels, width: size.0, height: size.1)
        let source = try #require(CGImageSourceCreateWithData(frame.jpeg as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifDateTimeOriginal] == nil)
        #expect((properties[kCGImagePropertyOrientation] as? Int ?? 1) == 1)
    }

    @Test(arguments: Array(1...8))
    func photoOrientationIsAppliedBeforeFit(_ orientation: Int) async throws {
        let root = try temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("synthetic-oriented.jpg")
        try markedImage(width: 800, height: 400, orientation: orientation).write(to: url)
        let rendered = try await ResearchEvidenceRenderer.render(url, kind: .photo, revision: .r2)
        let swapsAxes = (5...8).contains(orientation)
        #expect(rendered.width == (swapsAxes ? 400 : 800))
        #expect(rendered.height == (swapsAxes ? 800 : 400))
        let frame = try #require(rendered.frames.first)
        let pixels = try Pixels(frame.jpeg)
        // Independent EXIF orientation table, in ordered left/right/top/bottom
        // scanline positions. The generated source has red/green/blue/yellow
        // edges respectively. Sets would miss mirrors and 180-degree mistakes.
        // Do not derive this table using ImageIO's transform implementation.
        let expected: [String]
        switch orientation {
        case 1: expected = ["red", "green", "blue", "yellow"]       // Normal.
        case 2: expected = ["green", "red", "blue", "yellow"]       // Horizontal mirror.
        case 3: expected = ["green", "red", "yellow", "blue"]       // 180 degrees.
        case 4: expected = ["red", "green", "yellow", "blue"]       // Vertical mirror.
        case 5: expected = ["blue", "yellow", "red", "green"]       // Top-left diagonal transpose.
        case 6: expected = ["yellow", "blue", "red", "green"]       // 90 degrees clockwise.
        case 7: expected = ["yellow", "blue", "green", "red"]       // Anti-diagonal transpose.
        default: expected = ["blue", "yellow", "green", "red"]      // 90 degrees counterclockwise.
        }
        #expect(orderedEdgeColors(pixels, width: rendered.width, height: rendered.height) == expected)
        checkBars(pixels, width: rendered.width, height: rendered.height)
        try ResearchEvidenceRenderer.validateJPEG(frame.jpeg)
    }

    @Test func omittedRevisionRetainsR1PixelsAndR2IsNotRelabelledCrop() async throws {
        let root = try temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("synthetic-landscape.jpg")
        try markedImage(width: 800, height: 400).write(to: url)
        let legacy = try await ResearchEvidenceRenderer.render(url, kind: .photo)
        let r1 = try await ResearchEvidenceRenderer.render(url, kind: .photo, revision: .r1)
        let r2 = try await ResearchEvidenceRenderer.render(url, kind: .photo, revision: .r2)
        let legacyJPEG = try #require(legacy.frames.first).jpeg
        let r1JPEG = try #require(r1.frames.first).jpeg
        let r2JPEG = try #require(r2.frames.first).jpeg
        #expect(legacyJPEG == r1JPEG)
        #expect(r1JPEG != r2JPEG)
        let cropped = try Pixels(r1JPEG), fitted = try Pixels(r2JPEG)
        // Crop removes both side markers. Fit retains both and adds real black bars.
        #expect(cropped.color(x: 76, y: 512) == "white")
        #expect(cropped.color(x: 691, y: 512) == "white")
        #expect(fitted.color(x: 76, y: 512) == "red")
        #expect(fitted.color(x: 691, y: 512) == "green")
        #expect(cropped.color(x: 384, y: 32) != "black")
        #expect(fitted.color(x: 384, y: 32) == "black")
    }

    @Test func V04ReopenUsesPinnedRevisionAndLeavesR1AndOriginalsUnchanged() async throws {
        let root = try temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        let first = try await importedPhoto(store, width: 800, height: 400)
        let second = try await importedPhoto(store, width: 400, height: 800)
        let ledgerURL = root.appendingPathComponent("library/raw-asset-ledger.json")
        let ledgerBefore = try Data(contentsOf: ledgerURL)
        let r1 = try await ResearchEvidencePackageBuilder(baseURL: root, store: store).build(selectedIDs: [first.id])
        let old = try await r1.checkedPayload(selectedIDs: [first.id], store: store)
        let package = try await ResearchEvidencePackageBuilder(baseURL: root, store: store, revision: .r2)
            .build(selectedIDs: [second.id, first.id])
        let payload = try await package.checkedPayload(selectedIDs: [second.id, first.id], store: store)
        #expect(package.request.revision == .r2)
        #expect(payload.request.revision == .r2)
        #expect(payload.request.manifestData == package.request.manifestData)
        #expect(payload.request.manifestSHA256 == package.request.manifestSHA256)
        #expect(package.directory.deletingLastPathComponent().lastPathComponent == "ResearchEvidenceV04")
        #expect(r1.directory.deletingLastPathComponent().lastPathComponent == "ResearchEvidenceV03")
        let manifest = try JSONDecoder().decode(ResearchJSONValue.self, from: payload.request.manifestData)
        #expect(try manifest.text("bundle_version") == "DIARY_ONE_APP_LIBRARY_BUNDLE_V04")
        #expect(try manifest.required("normalization").text("spatial_transform") == "ASPECT_FIT_LETTERBOX")
        #expect(try manifest.required("normalization").text("temporal_transform") == "PHONE_TEST_DURATION_WINDOWS_V01")
        #expect(try manifest.required("device").text("sdk_version") == "ios-research-evidence-v0.4")
        let assets = try manifest.list("assets")
        #expect(try assets.map { try $0.text("asset_id") } == [second, first].map { "asset_" + $0.id.uuidString.lowercased() })
        for asset in assets {
            for frame in try asset.list("frames") {
                #expect(try frame.text("spatial_transform") == "ASPECT_FIT_LETTERBOX")
                #expect(try frame.required("source_timestamp_ms") == .null)
            }
        }
        let wire = String(decoding: payload.request.manifestData, as: UTF8.self)
        for forbidden in ["capture_time", "local_day", "source_display_name", "latitude", "private-marker", "private-source-id"] {
            #expect(!wire.contains(forbidden))
        }
        #expect(payload.parts.count == 3)
        for (part, size) in zip(payload.parts.dropFirst(), [(400, 800), (800, 400)]) {
            let pixels = try Pixels(part.data)
            let edges = edgeColors(pixels, width: size.0, height: size.1)
            #expect(edges.horizontal == Set(["red", "green"]))
            #expect(edges.vertical == Set(["blue", "yellow"]))
            checkBars(pixels, width: size.0, height: size.1)
        }
        let oldAfter = try await r1.checkedPayload(selectedIDs: [first.id], store: store)
        #expect(oldAfter.parts.map(\.data) == old.parts.map(\.data))
        #expect(try Data(contentsOf: ledgerURL) == ledgerBefore)
        for asset in [first, second] {
            let original = try await store.mediaURL(for: asset)
            #expect(PinnedResearchSchema.digest(try Data(contentsOf: original)) == asset.contentSHA256)
        }
        for directory in ["ResearchEvidenceV03", "ResearchEvidenceV04"] {
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(directory).path).count == 1)
        }
        #expect(throws: (any Error).self) {
            try X02V041ResearchAdapter().prepareRequest(manifestData: payload.request.manifestData,
                                                       expectedRawAssetIDs: Set([first.id, second.id]))
        }
        #expect(throws: (any Error).self) {
            try X02V041ResearchAdapter(revision: .r2).prepareRequest(manifestData: old.request.manifestData,
                                                                   expectedRawAssetIDs: Set([first.id]))
        }
    }

    @Test(arguments: ["manifest", "frame", "extra", "removedSelection"])
    func V04PayloadRevalidationFailsClosed(_ mutation: String) async throws {
        let root = try temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        let asset = try await importedPhoto(store, width: 400, height: 800)
        let package = try await ResearchEvidencePackageBuilder(baseURL: root, store: store, revision: .r2).build(selectedIDs: [asset.id])
        let payload = try await package.checkedPayload(selectedIDs: [asset.id], store: store)
        switch mutation {
        case "manifest":
            try (payload.request.manifestData + Data([32])).write(to: package.directory.appendingPathComponent("bundle.json"))
        case "frame":
            let part = try #require(payload.parts.last)
            try Data("changed".utf8).write(to: package.directory.appendingPathComponent(part.relativePath))
        case "extra":
            try Data("not selected".utf8).write(to: package.directory.appendingPathComponent("extra.jpg"))
        default:
            _ = try await store.deleteAssets(for: asset.localDay)
        }
        await #expect(throws: (any Error).self) {
            try await package.checkedPayload(selectedIDs: [asset.id], store: store)
        }
    }

    @Test(arguments: [1, 10, 11, 16, 30, 31, 73, 90, 91])
    func V04VideoDecodeKeepsDurationWindowsAndPreferredTransform(_ seconds: Int) async throws {
        let root = try temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
        let asset = try await importedVideo(store, seconds: seconds)
        let package = try await ResearchEvidencePackageBuilder(baseURL: root, store: store, revision: .r2).build(selectedIDs: [asset.id])
        let payload = try await package.checkedPayload(selectedIDs: [asset.id], store: store)
        let json = try JSONDecoder().decode(ResearchJSONValue.self, from: payload.request.manifestData)
        let item = try #require(json.list("assets").first)
        let duration = try item.integer("original_duration_ms")
        #expect(abs(duration - seconds * 1_000) <= 1)
        // Generated video is 160x80, with a preferred 90-degree rotation.
        // Its white pixels test transformed dimensions, letterbox, and sampling
        // only; they do not prove clockwise/counterclockwise rotation direction.
        #expect(try item.integer("original_width") == 80)
        #expect(try item.integer("original_height") == 160)
        let expected = seconds <= 10 ? 3 : seconds <= 30 ? 4 : seconds <= 90 ? 8 : 12
        let frames = try item.list("frames")
        #expect(frames.count == expected)
        let times = try frames.map { try $0.integer("source_timestamp_ms") }
        #expect(times == times.sorted())
        #expect(Set(times).count == expected)
        #expect(times.allSatisfy { $0 >= 0 && $0 <= duration })
        let plan = try AppLibraryEvidenceBuilder.samplingPlan(mediaKind: .video, durationMS: duration)
        for (frame, sample) in zip(frames, plan) {
            #expect(try frame.integer("window_index") == sample.windowIndex)
            #expect(try frame.integer("window_count") == sample.windowCount)
            #expect(try frame.integer("canonical_offset_ms") == sample.canonicalOffsetMS)
            #expect(try frame.text("sample_role") == sample.sampleRole)
            #expect(try frame.text("spatial_transform") == "ASPECT_FIT_LETTERBOX")
        }
        #expect(payload.parts.count == expected + 1)
        for part in payload.parts.dropFirst() {
            try ResearchEvidenceRenderer.validateJPEG(part.data)
            let pixels = try Pixels(part.data)
            checkBars(pixels, width: 80, height: 160)
            #expect(pixels.color(x: 384, y: 512) == "white")
        }
    }

    private func temporary() throws -> URL {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("R2EvidenceTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        return root
    }

    private func markedImage(width: Int, height: Int, orientation: Int = 1) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let w = CGFloat(width), h = CGFloat(height)
        for (color, rect) in [
            (CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1), CGRect(x: 0, y: 0, width: w / 5, height: h)),
            (CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1), CGRect(x: w * 4 / 5, y: 0, width: w / 5, height: h)),
            // Quartz drawing has a lower-left origin, whereas the encoded JPEG
            // and Pixels reader are sampled in top-to-bottom scanline order.
            // Therefore blue TOP is high Quartz y, yellow BOTTOM is low y.
            (CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1), CGRect(x: w / 5, y: h * 4 / 5, width: w * 3 / 5, height: h / 5)),
            (CGColor(srgbRed: 1, green: 1, blue: 0, alpha: 1), CGRect(x: w / 5, y: 0, width: w * 3 / 5, height: h / 5))
        ] { context.setFillColor(color); context.fill(rect) }
        let image = try #require(context.makeImage()), data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 1.0,
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 31.0, kCGImagePropertyGPSLongitude: 121.0],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2020:01:02 03:04:05"]] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ResearchAdmissionError.inaccessible }
        return data as Data
    }

    private func importedPhoto(_ store: FileRawAssetStore, width: Int, height: Int) async throws -> RawAsset {
        let workspace = try await store.beginImport()
        let bytes = try markedImage(width: width, height: height)
        let name = "private-marker.jpg"
        try bytes.write(to: workspace.directory.appendingPathComponent(name))
        return try await commit(store, workspace: workspace, bytes: bytes, name: name, kind: .photo)
    }

    private func importedVideo(_ store: FileRawAssetStore, seconds: Int) async throws -> RawAsset {
        let workspace = try await store.beginImport(), name = "synthetic-rotated.mp4"
        let url = workspace.directory.appendingPathComponent(name)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video,
            outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 160, AVVideoHeightKey: 80])
        input.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 80, ty: 0)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
            sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                                         kCVPixelBufferWidthKey as String: 160, kCVPixelBufferHeightKey as String: 80])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ResearchAdmissionError.inaccessible }
        writer.startSession(atSourceTime: .zero)
        for index in 0..<(seconds * 10) {
            while !input.isReadyForMoreMediaData {
                try Task.checkCancellation()
                guard writer.status == .writing else { throw writer.error ?? ResearchAdmissionError.inaccessible }
                await Task.yield()
            }
            let pool = try #require(adaptor.pixelBufferPool)
            var candidate: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &candidate) == kCVReturnSuccess,
                  let buffer = candidate else { throw ResearchAdmissionError.inaccessible }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer) { memset(base, 255, CVPixelBufferGetDataSize(buffer)) }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(index), timescale: 10)) else {
                throw writer.error ?? ResearchAdmissionError.inaccessible
            }
        }
        writer.endSession(atSourceTime: CMTime(value: Int64(seconds), timescale: 1))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ResearchAdmissionError.inaccessible }
        return try await commit(store, workspace: workspace, bytes: Data(contentsOf: url), name: name, kind: .video)
    }

    private func commit(_ store: FileRawAssetStore, workspace: RawAssetImportWorkspace, bytes: Data,
                        name: String, kind: RawMediaKind) async throws -> RawAsset {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let asset = PreparedRawAsset(id: UUID(), source: .photoLibraryTest, kind: kind, importedAt: date,
            capturedAt: date, captureTimeTrust: .photoLibraryAsset, captureTimeZoneIdentifier: "Asia/Shanghai",
            captureUTCOffsetMinutes: 480, sourceAssetIdentifier: "private-source-id",
            location: .init(latitude: 31, longitude: 121, altitudeMeters: nil, horizontalAccuracyMeters: nil, source: .photoLibraryAsset),
            localDay: LocalDay(date: date, timeZone: .gmt), durationSeconds: nil, pixelWidth: 1, pixelHeight: 1,
            fileSizeBytes: Int64(bytes.count), contentSHA256: PinnedResearchSchema.digest(bytes), selectionOrder: 0, stagedFilename: name)
        let receipt = try await store.commitImport([asset], from: workspace)
        return try #require(receipt.importedAssets.first)
    }

    private func fittedRect(width: Int, height: Int) -> CGRect {
        let scale = min(768.0 / Double(width), 1_024.0 / Double(height))
        let w = Double(width) * scale, h = Double(height) * scale
        return CGRect(x: (768 - w) / 2, y: (1_024 - h) / 2, width: w, height: h)
    }

    private func edgeColors(_ pixels: Pixels, width: Int, height: Int) -> (horizontal: Set<String>, vertical: Set<String>) {
        let ordered = orderedEdgeColors(pixels, width: width, height: height)
        return (Set(ordered.prefix(2)), Set(ordered.suffix(2)))
    }

    private func orderedEdgeColors(_ pixels: Pixels, width: Int, height: Int) -> [String] {
        let rect = fittedRect(width: width, height: height)
        return [pixels.color(x: Int(rect.minX + rect.width * 0.1), y: 512),
                pixels.color(x: Int(rect.maxX - rect.width * 0.1), y: 512),
                pixels.color(x: 384, y: Int(rect.minY + rect.height * 0.1)),
                pixels.color(x: 384, y: Int(rect.maxY - rect.height * 0.1))]
    }

    private func checkBars(_ pixels: Pixels, width: Int, height: Int) {
        let rect = fittedRect(width: width, height: height)
        if rect.minX > 4 {
            #expect(pixels.color(x: Int(rect.minX / 2), y: 512) == "black")
            #expect(pixels.color(x: Int(768 - rect.minX / 2), y: 512) == "black")
        }
        if rect.minY > 4 {
            #expect(pixels.color(x: 384, y: Int(rect.minY / 2)) == "black")
            #expect(pixels.color(x: 384, y: Int(1_024 - rect.minY / 2)) == "black")
        }
        #expect(pixels.color(x: 384, y: 512) == "white")
    }

    private struct Pixels {
        let bytes: [UInt8]
        init(_ data: Data) throws {
            let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(image.width == 768)
            #expect(image.height == 1_024)
            let context = try #require(CGContext(data: nil, width: 768, height: 1_024, bitsPerComponent: 8, bytesPerRow: 768 * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 768, height: 1_024))
            let pointer = try #require(context.data)
            bytes = Array(UnsafeBufferPointer(start: pointer.assumingMemoryBound(to: UInt8.self), count: 768 * 1_024 * 4))
        }
        func color(x: Int, y: Int) -> String {
            guard (0..<768).contains(x), (0..<1_024).contains(y) else { return "out-of-bounds" }
            let offset = (y * 768 + x) * 4
            let r = bytes[offset], g = bytes[offset + 1], b = bytes[offset + 2]
            if r < 40 && g < 40 && b < 40 { return "black" }
            if r > 170 && g > 170 && b > 170 { return "white" }
            if r > 170 && g > 170 && b < 90 { return "yellow" }
            if r > 170 && g < 90 && b < 90 { return "red" }
            if r < 90 && g > 170 && b < 90 { return "green" }
            if r < 90 && g < 90 && b > 170 { return "blue" }
            return "other(\(r),\(g),\(b))"
        }
    }
}

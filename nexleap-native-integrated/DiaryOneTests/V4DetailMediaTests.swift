import Foundation
import XCTest
@testable import DiaryOneInternal

final class V4DetailMediaTests: XCTestCase {
    private func asset(source: RawAssetSource = .diaryOneAuto, kind: RawMediaKind = .video,
                       trust: CaptureTimeTrust = .embeddedMetadata,
                       zone: CaptureTimeZoneSource? = .embeddedOffset) -> RawAsset {
        .init(id: UUID(), source: source, kind: kind, importedAt: Date(), capturedAt: Date(timeIntervalSince1970: 0),
            captureTimeTrust: trust, captureTimeZoneIdentifier: "Australia/Brisbane", captureUTCOffsetMinutes: 600,
            captureTimeZoneSource: zone, localDay: LocalDay(rawValue: "1970-01-01"), durationSeconds: kind == .video ? 12 : nil,
            pixelWidth: 768, pixelHeight: 1024, fileSizeBytes: 1, contentSHA256: String(repeating: "a", count: 64),
            selectionOrder: 0, relativeMediaPath: "original.mp4")
    }
    private func selected(_ value: RawAsset, start: Int = 1000, end: Int = 5000) -> V4ChapterResult.Chapter.Media {
        .init(asset_id: value.id.uuidString.lowercased(), representative_frame_id: "frame_\(value.id.uuidString.lowercased())_00",
            start_ms: value.kind == .video ? start : nil, end_ms: value.kind == .video ? end : nil)
    }
    private let original = URL(fileURLWithPath: "/tmp/native-original.mp4")
    private let derived = URL(fileURLWithPath: "/tmp/native-derived.mp4")

    func testOnlyExplicitAutomaticVideoGetsLivePresentation() async throws {
        let value = asset(), clip = derived
        let builder = V4DetailMediaBuilder { source, hash, start, end in
            XCTAssertEqual(source.lastPathComponent, "native-original.mp4")
            XCTAssertEqual(start, 1000); XCTAssertEqual(end, 5000)
            return clip
        }
        let media = try await builder.make(asset: value, selected: selected(value), source: original)
        XCTAssertEqual(media.presentationKind, .live)
        XCTAssertEqual(media.durationSeconds, 4)
        XCTAssertEqual(media.url, derived)
        XCTAssertFalse(media.capturedByYou)
    }
    func testImportedAndManualVideosKeepOriginalDurationAndSource() async throws {
        let builder = V4DetailMediaBuilder { _, _, _, _ in XCTFail("Must not export imported/manual video"); throw CancellationError() }
        for source in [RawAssetSource.photoLibraryTest, .localFileTest, .diaryOneManual] {
            let value = asset(source: source)
            let media = try await builder.make(asset: value, selected: selected(value), source: original)
            XCTAssertEqual(media.presentationKind, .video)
            XCTAssertEqual(media.url, original)
            XCTAssertEqual(media.durationSeconds, 12)
            XCTAssertEqual(media.capturedByYou, source == .diaryOneManual)
        }
    }
    func testPhotoNeverGetsInventedMotion() async throws {
        let value = asset(kind: .photo)
        let builder = V4DetailMediaBuilder { _, _, _, _ in XCTFail("Photo is not Live"); throw CancellationError() }
        let media = try await builder.make(asset: value, selected: selected(value), source: original)
        XCTAssertEqual(media.presentationKind, .photo)
        XCTAssertNil(media.durationSeconds)
    }
    func testShortOrOutOfRangeSelectionIsNotLabelledLive() async throws {
        let value = asset()
        let builder = V4DetailMediaBuilder { _, _, _, _ in XCTFail("Invalid range"); throw CancellationError() }
        for selection in [selected(value, start: 0, end: 1000), selected(value, start: 1000, end: 13000)] {
            let media = try await builder.make(asset: value, selected: selection, source: original)
            XCTAssertEqual(media.presentationKind, .video)
            XCTAssertEqual(media.durationSeconds, 12)
        }
    }
    func testLongAutomaticSelectionReportsActualFiveSecondClip() async throws {
        let value = asset(), clip = derived
        let builder = V4DetailMediaBuilder { _, _, _, _ in clip }
        let media = try await builder.make(asset: value, selected: selected(value, start: 0, end: 12000), source: original)
        XCTAssertEqual(media.presentationKind, .live)
        XCTAssertEqual(media.durationSeconds, 5)
    }
    func testFailedClipExportPreservesOriginalWithoutLiveLabel() async throws {
        let value = asset()
        let builder = V4DetailMediaBuilder { _, _, _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        let media = try await builder.make(asset: value, selected: selected(value), source: original)
        XCTAssertEqual(media.presentationKind, .video)
        XCTAssertEqual(media.url, original)
        XCTAssertEqual(media.durationSeconds, 12)
    }
    func testChangedOriginalIsNotPresentedAsAcceptedMedia() async throws {
        let value = asset()
        let builder = V4DetailMediaBuilder { _, _, _, _ in throw V4IntegrationError.invalidLocalMedia }
        let media = try await builder.make(asset: value, selected: selected(value), source: original)
        XCTAssertNil(media.url)
        XCTAssertEqual(media.presentationKind, .video)
    }
    func testDerivativeFailureDoesNotHideValidatedOriginal() async throws {
        let value = asset()
        let builder = V4DetailMediaBuilder { _, _, _, _ in throw V4IntegrationError.derivedMediaUnavailable }
        let media = try await builder.make(asset: value, selected: selected(value), source: original)
        XCTAssertEqual(media.url, original)
        XCTAssertEqual(media.presentationKind, .video)
        XCTAssertEqual(media.durationSeconds, 12)
    }
    func testCancellationDoesNotBecomeSuccessfulFallback() async throws {
        let value = asset()
        let builder = V4DetailMediaBuilder { _, _, _, _ in throw CancellationError() }
        do { _ = try await builder.make(asset: value, selected: selected(value), source: original); XCTFail("Cancelled") }
        catch is CancellationError {}
    }
    func testMissingOriginalNeverInvokesExport() async throws {
        let value = asset()
        let builder = V4DetailMediaBuilder { _, _, _, _ in XCTFail("No source"); throw CancellationError() }
        let media = try await builder.make(asset: value, selected: selected(value), source: nil)
        XCTAssertNil(media.url)
        XCTAssertEqual(media.presentationKind, .video)
    }
    func testCaptureLabelRequiresTrustedTimeAndKnownOriginalOffset() {
        XCTAssertEqual(V4DetailMediaBuilder.captureLabel(asset()), "10:00 AM")
        XCTAssertNil(V4DetailMediaBuilder.captureLabel(asset(trust: .importFallback)))
        XCTAssertNil(V4DetailMediaBuilder.captureLabel(asset(zone: .importDeviceFallback)))
        XCTAssertNil(V4DetailMediaBuilder.captureLabel(asset(zone: nil)))
    }
    func testHeroRangeStaysWithinSourceAndRejectsUnknownFocus() throws {
        XCTAssertEqual(try V4ClipRange.hero(focusMS: 0, sourceSeconds: 10), .init(startMS: 0, durationMS: 2000))
        XCTAssertEqual(try V4ClipRange.hero(focusMS: 9900, sourceSeconds: 10), .init(startMS: 8000, durationMS: 2000))
        XCTAssertThrowsError(try V4ClipRange.hero(focusMS: 10000, sourceSeconds: 10))
        XCTAssertThrowsError(try V4ClipRange.hero(focusMS: -1, sourceSeconds: 10))
        XCTAssertThrowsError(try V4ClipRange.hero(focusMS: 0, sourceSeconds: .nan))
    }
    func testLiveRangePreservesSelectionAndCapsFiveSeconds() throws {
        XCTAssertEqual(try V4ClipRange.live(startMS: 1000, endMS: 10000, sourceSeconds: 12), .init(startMS: 1000, durationMS: 5000))
        XCTAssertThrowsError(try V4ClipRange.live(startMS: 0, endMS: 1000, sourceSeconds: 12))
        XCTAssertThrowsError(try V4ClipRange.live(startMS: 1000, endMS: 13000, sourceSeconds: 12))
    }
    func testSuspendedDerivativeServiceCannotStartNewWork() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let cache = V4DerivedMediaCache(root: root)
        await cache.suspendAndWait()
        do {
            _ = try await cache.hero(source: original, sourceHash: String(repeating: "a", count: 64), focusMS: 0)
            XCTFail("Suspended cache")
        } catch is CancellationError {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }
}

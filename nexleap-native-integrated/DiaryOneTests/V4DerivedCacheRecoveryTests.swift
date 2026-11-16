import Foundation
import XCTest
@testable import DiaryOneInternal

final class V4DerivedCacheRecoveryTests: XCTestCase {
    private let sourceHash = String(repeating: "a", count: 64)
    private let range = V4ClipRange(startMS: 1000, durationMS: 2000)
    private func fixture(_ body: (URL, URL, URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root, root.appendingPathComponent("clip.mp4"), root.appendingPathComponent("clip.json"))
    }
    private func seed(_ media: URL, _ receipt: URL) throws {
        // Receipt-integrity fixture, not a playable AVFoundation export.
        let bytes = Data("derivative-fixture".utf8)
        try bytes.write(to: media)
        let record = V4DerivedCacheEntry(version: 2, sourceHash: sourceHash, role: "hero", range: range,
            mediaHash: PinnedResearchSchema.digest(bytes))
        try JSONEncoder().encode(record).write(to: receipt)
    }
    private func cached(_ media: URL, _ receipt: URL) throws -> URL? {
        try V4DerivedCacheEntry.cached(media: media, receipt: receipt, sourceHash: sourceHash, role: "hero", range: range)
    }
    func testMissingPairRequiresGeneration() throws {
        try fixture { _, media, receipt in
            try V4DerivedCacheEntry.validateDestinations(media: media, receipt: receipt)
            XCTAssertNil(try cached(media, receipt))
        }
    }
    func testExactReceiptAndMediaAreReused() throws {
        try fixture { _, media, receipt in
            try seed(media, receipt)
            XCTAssertEqual(try cached(media, receipt), media)
        }
    }
    func testBrokenReceiptRequiresRegenerationWithoutDeletingMedia() throws {
        try fixture { _, media, receipt in
            try seed(media, receipt)
            try Data("{".utf8).write(to: receipt)
            XCTAssertNil(try cached(media, receipt))
            XCTAssertTrue(FileManager.default.fileExists(atPath: media.path))
        }
    }
    func testChangedDerivedBytesRequireRegeneration() throws {
        try fixture { _, media, receipt in
            try seed(media, receipt)
            try Data("changed-derivative".utf8).write(to: media)
            XCTAssertNil(try cached(media, receipt))
        }
    }
    func testSourceRoleAndRangeMustMatchReceipt() throws {
        try fixture { _, media, receipt in
            try seed(media, receipt)
            XCTAssertNil(try V4DerivedCacheEntry.cached(media: media, receipt: receipt,
                sourceHash: String(repeating: "b", count: 64), role: "hero", range: range))
            XCTAssertNil(try V4DerivedCacheEntry.cached(media: media, receipt: receipt,
                sourceHash: sourceHash, role: "live", range: range))
            XCTAssertNil(try V4DerivedCacheEntry.cached(media: media, receipt: receipt,
                sourceHash: sourceHash, role: "hero", range: .init(startMS: 0, durationMS: 2000)))
        }
    }
    func testInterruptedPairIsNotPublished() throws {
        try fixture { _, media, receipt in
            try seed(media, receipt)
            try FileManager.default.removeItem(at: receipt)
            XCTAssertNil(try cached(media, receipt))
            try seed(media, receipt)
            try FileManager.default.removeItem(at: media)
            XCTAssertNil(try cached(media, receipt))
        }
    }
    func testEmptyDerivedFileIsRepairable() throws {
        try fixture { _, media, receipt in
            try seed(media, receipt)
            try Data().write(to: media)
            try V4DerivedCacheEntry.validateDestinations(media: media, receipt: receipt)
            XCTAssertNil(try cached(media, receipt))
        }
    }
    func testDirectoryIsNeverOverwrittenAsDerivative() throws {
        try fixture { _, media, receipt in
            try FileManager.default.createDirectory(at: receipt, withIntermediateDirectories: true)
            XCTAssertThrowsError(try V4DerivedCacheEntry.validateDestinations(media: media, receipt: receipt))
            XCTAssertTrue(FileManager.default.fileExists(atPath: receipt.path))
        }
    }
    func testSymbolicLinkIsRejectedWithoutChangingItsTarget() throws {
        try fixture { root, media, receipt in
            let original = root.appendingPathComponent("original.bin"), bytes = Data("original".utf8)
            try bytes.write(to: original)
            try FileManager.default.createSymbolicLink(at: media, withDestinationURL: original)
            XCTAssertThrowsError(try V4DerivedCacheEntry.validateDestinations(media: media, receipt: receipt))
            XCTAssertEqual(try Data(contentsOf: original), bytes)
        }
    }
    func testMissingSourceIsNotTreatedAsDerivativeFailure() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let cache = V4DerivedMediaCache(root: root.appendingPathComponent("Cache"))
        do {
            _ = try await cache.hero(source: root.appendingPathComponent("missing.mp4"), sourceHash: sourceHash, focusMS: 0)
            XCTFail("Missing original")
        } catch V4IntegrationError.invalidLocalMedia {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }
    func testChangedSourceIsRejectedBeforeCacheCreation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source.mp4"), cacheRoot = root.appendingPathComponent("Cache")
        try Data("changed-source".utf8).write(to: source)
        let cache = V4DerivedMediaCache(root: cacheRoot)
        do {
            _ = try await cache.hero(source: source, sourceHash: sourceHash, focusMS: 0)
            XCTFail("Changed original")
        } catch V4IntegrationError.invalidLocalMedia {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: cacheRoot.path))
    }
}

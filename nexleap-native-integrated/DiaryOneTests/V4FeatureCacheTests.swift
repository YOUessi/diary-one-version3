import Foundation
import XCTest
@testable import DiaryOneInternal

private actor FeatureInferenceCounter {
    private(set) var calls = 0
    func infer(_ data: Data) -> [Float] {
        calls += 1
        return [Float(1)] + Array(repeating: Float(0), count: 511)
    }
}

final class V4FeatureCacheTests: XCTestCase {
    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    func testIdenticalEvidenceReusesInferenceAcrossCacheRestart() async throws {
        let root = folder(), jpeg = Data("current rendered pixels".utf8)
        defer { try? FileManager.default.removeItem(at: root) }
        let count = FeatureInferenceCounter()
        let first = try await V4FeatureCache(root: root).embedding(jpeg: jpeg) { await count.infer($0) }
        let second = try await V4FeatureCache(root: root).embedding(jpeg: jpeg) { await count.infer($0) }
        XCTAssertEqual(first, second)
        let calls = await count.calls
        XCTAssertEqual(calls, 1)
    }

    func testPixelsModelAndPreprocessingEachInvalidateCache() async throws {
        let root = folder(), jpeg = Data("original evidence".utf8)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = V4FeatureCache(root: root), count = FeatureInferenceCounter()
        _ = try await cache.embedding(jpeg: jpeg) { await count.infer($0) }
        _ = try await cache.embedding(jpeg: Data("different evidence".utf8)) { await count.infer($0) }
        _ = try await cache.embedding(jpeg: jpeg, modelHash: "changed-model") { await count.infer($0) }
        _ = try await cache.embedding(jpeg: jpeg, preprocessing: "changed-preprocessing") { await count.infer($0) }
        let calls = await count.calls
        XCTAssertEqual(calls, 4)
    }

    func testAccountsNeverReadOneAnothersCache() async throws {
        let root = folder(), jpeg = Data("same pixels".utf8)
        defer { try? FileManager.default.removeItem(at: root) }
        let count = FeatureInferenceCounter()
        _ = try await V4FeatureCache(root: root.appendingPathComponent("account-a")).embedding(jpeg: jpeg) { await count.infer($0) }
        _ = try await V4FeatureCache(root: root.appendingPathComponent("account-b")).embedding(jpeg: jpeg) { await count.infer($0) }
        let calls = await count.calls
        XCTAssertEqual(calls, 2)
    }

    func testChangedVectorEvenWithValidUnitNormIsRecomputed() async throws {
        let root = folder(), jpeg = Data("evidence".utf8)
        defer { try? FileManager.default.removeItem(at: root) }
        let count = FeatureInferenceCounter(), cache = V4FeatureCache(root: root)
        _ = try await cache.embedding(jpeg: jpeg) { await count.infer($0) }
        let file = root.appendingPathComponent(V4FeatureCache.key(jpeg: jpeg,
            modelHash: V4MobileCLIP.modelHash, preprocessing: V4FeatureCache.preprocessing) + ".json")
        var entry = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        entry["vector"] = [Float(0), Float(1)] + Array(repeating: Float(0), count: 510)
        try JSONSerialization.data(withJSONObject: entry).write(to: file)
        let result = try await cache.embedding(jpeg: jpeg) { await count.infer($0) }
        XCTAssertEqual(result.first, 1)
        let calls = await count.calls
        XCTAssertEqual(calls, 2)
    }

    func testBrokenCacheAndUnavailableCacheStorageDoNotBlockInference() async throws {
        let root = folder(), jpeg = Data("evidence".utf8)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let key = V4FeatureCache.key(jpeg: jpeg, modelHash: V4MobileCLIP.modelHash,
            preprocessing: V4FeatureCache.preprocessing)
        try Data("broken".utf8).write(to: root.appendingPathComponent(key + ".json"))
        let count = FeatureInferenceCounter()
        _ = try await V4FeatureCache(root: root).embedding(jpeg: jpeg) { await count.infer($0) }
        let blockedRoot = root.appendingPathComponent("a-file-not-a-directory")
        try Data().write(to: blockedRoot)
        _ = try await V4FeatureCache(root: blockedRoot).embedding(jpeg: jpeg) { await count.infer($0) }
        let calls = await count.calls
        XCTAssertEqual(calls, 2)
    }

    func testCacheEvictionDoesNotDeleteUnrelatedAccountFiles() async throws {
        let root = folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let cacheRoot = root.appendingPathComponent("FeatureCache")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let unrelated = root.appendingPathComponent("original.jpg")
        try Data("original must remain".utf8).write(to: unrelated)
        let cache = V4FeatureCache(root: cacheRoot, maximumEntries: 1), count = FeatureInferenceCounter()
        _ = try await cache.embedding(jpeg: Data("first".utf8)) { await count.infer($0) }
        _ = try await cache.embedding(jpeg: Data("second".utf8)) { await count.infer($0) }
        let files = try FileManager.default.contentsOfDirectory(atPath: cacheRoot.path)
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(try Data(contentsOf: unrelated), Data("original must remain".utf8))
    }

    func testInvalidInferenceAndCancellationAreNeverCached() async throws {
        let root = folder(), jpeg = Data("evidence".utf8)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = V4FeatureCache(root: root)
        do {
            _ = try await cache.embedding(jpeg: jpeg) { _ in Array(repeating: Float(0), count: 512) }
            XCTFail("Zero vectors must not enter evidence or cache")
        } catch V4IntegrationError.invalidResponse {}
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await cache.embedding(jpeg: jpeg) { _ in
                XCTFail("Cancelled work must not run inference")
                return [Float(1)] + Array(repeating: Float(0), count: 511)
            }
        }
        do { _ = try await cancelled.value; XCTFail("Cancellation should propagate") }
        catch is CancellationError {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }
}

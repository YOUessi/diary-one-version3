import Foundation
import UIKit
import XCTest
@testable import DiaryOneInternal

@MainActor final class V4ShareArtifactTests: XCTestCase {
    private actor Recorder {
        struct Call: Sendable {
            let operation: V4ShareArtifactService.Operation
            let count: Int
            let style: String?
            let title: String?
        }
        private(set) var calls: [Call] = []
        func record(_ operation: V4ShareArtifactService.Operation, images: [Data], style: String?, title: String?) {
            calls.append(.init(operation: operation, count: images.count, style: style, title: title))
        }
    }
    private struct Fixture {
        let root: URL
        let vault: V4CredentialVault
        let client: V4BFFClient
        let store: FileRawAssetStore
        let repository: V4ChapterRepository
        let saved: V4SavedRevision
        let output: Data
        var assetID: String { saved.assets[0].id.uuidString.lowercased() }
        func service(_ renderer: @escaping V4ShareArtifactService.Renderer) -> V4ShareArtifactService {
            .init(scope: saved.scope, root: root.appendingPathComponent("ShareArtifacts"),
                rawRoot: root.appendingPathComponent("RawAssets"), store: store,
                repository: repository, client: client, renderer: renderer)
        }
        func cleanup() { try? vault.remove(); try? FileManager.default.removeItem(at: root) }
    }
    private func fixture() async throws -> Fixture {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let scope = UUID().uuidString, vault = V4CredentialVault(account: "share-test-" + UUID().uuidString)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 48))
        let image = renderer.image { context in
            UIColor.green.setFill(); context.fill(CGRect(x: 0, y: 0, width: 32, height: 48))
        }
        let bytes = try XCTUnwrap(image.jpegData(compressionQuality: 0.8))
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("RawAssets"))
        let workspace = try await store.beginImport(), id = UUID(), name = "selected.jpg"
        try bytes.write(to: workspace.directory.appendingPathComponent(name))
        let prepared = PreparedRawAsset(id: id, source: .photoLibraryTest, kind: .photo,
            importedAt: Date(), capturedAt: Date(), captureTimeTrust: .importFallback,
            captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0, sourceAssetIdentifier: nil,
            location: nil, localDay: LocalDay(rawValue: "2026-11-01"), durationSeconds: nil,
            pixelWidth: 32, pixelHeight: 48, fileSizeBytes: Int64(bytes.count),
            contentSHA256: PinnedResearchSchema.digest(bytes), selectionOrder: 0, stagedFilename: name)
        _ = try await store.commitImport([prepared], from: workspace)
        let committed = try await store.snapshot()
        let aid = id.uuidString.lowercased(), fid = "frame_\(aid)_00", session = UUID().uuidString
        let hash = String(repeating: "a", count: 64)
        let chapter = V4ChapterResult.Chapter(id: "chapter", title: "湖边", story: "湖边的路。", preview_story: nil,
            hero_asset_id: aid, hero_frame_id: fid,
            selected_media: [.init(asset_id: aid, representative_frame_id: fid, start_ms: nil, end_ms: nil)],
            theme_groups: [.init(id: "lake", theme_key: "lake", asset_ids: [aid], description: "湖边。")])
        let result = V4ChapterResult(schema_version: "DIARY_ONE_X02_PRODUCT_PREVIEW_V01",
            editor_policy: "EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08", session_id: session,
            bundle_manifest_sha256: hash, delivery_state: "READY_PRIMARY_COPY", chapters: [chapter])
        let saved = V4SavedRevision(scope: scope, day: "2026-11-01", revisionID: UUID().uuidString,
            jobID: UUID().uuidString, sessionID: session, manifestSHA256: hash, createdAt: Date(),
            assets: committed.assets, mediaURLs: [:], frameTimesMS: [:], result: result, status: "succeeded")
        let repository = V4ChapterRepository(root: root.appendingPathComponent("CloudRevisions"), scope: scope)
        try await repository.save(saved)
        try vault.save(.init(token: "synthetic-test-token", scope: scope, provider: .email))
        let client = try V4BFFClient(baseURL: XCTUnwrap(URL(string: "https://example.invalid")), vault: vault, expectedScope: scope)
        return Fixture(root: root, vault: vault, client: client, store: store, repository: repository, saved: saved, output: bytes)
    }

    func testCollageCreatesBoundArtifactAndReusesCacheAcrossServiceRecreation() async throws {
        let f = try await fixture(); defer { f.cleanup() }
        let recorder = Recorder(), output = f.output
        let render: V4ShareArtifactService.Renderer = { operation, images, style, title in
            await recorder.record(operation, images: images, style: style, title: title); return output
        }
        let first = try await f.service(render).collage(revisionID: f.saved.revisionID, chapterID: "chapter", assetIDs: [f.assetID])
        let second = try await f.service(render).collage(revisionID: f.saved.revisionID, chapterID: "chapter", assetIDs: [f.assetID])
        let calls = await recorder.calls
        XCTAssertEqual(first, second)
        XCTAssertEqual(try Data(contentsOf: first), output)
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls.first?.operation, .collage)
        XCTAssertEqual(calls.first?.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.deletingPathExtension().appendingPathExtension("json").path))
    }

    func testIllustrationCacheSeparatesStyleAndExactTitle() async throws {
        let f = try await fixture(); defer { f.cleanup() }
        let recorder = Recorder(), output = f.output
        let service = f.service { operation, images, style, title in
            await recorder.record(operation, images: images, style: style, title: title); return output
        }
        let a = try await service.illustration(revisionID: f.saved.revisionID, chapterID: "chapter", assetID: f.assetID, style: .A, title: "湖边")
        let b = try await service.illustration(revisionID: f.saved.revisionID, chapterID: "chapter", assetID: f.assetID, style: .B, title: "湖边")
        let c = try await service.illustration(revisionID: f.saved.revisionID, chapterID: "chapter", assetID: f.assetID, style: .A, title: "另一段回忆")
        let calls = await recorder.calls
        XCTAssertEqual(Set([a, b, c]).count, 3)
        XCTAssertEqual(calls.map(\.style), ["A", "B", "A"])
        XCTAssertEqual(calls.map(\.title), ["湖边", "湖边", "另一段回忆"])
    }

    func testArbitraryDuplicateAndExcessSourcesAreRejectedBeforeGeneration() async throws {
        let f = try await fixture(); defer { f.cleanup() }
        let recorder = Recorder(), output = f.output
        let service = f.service { operation, images, style, title in
            await recorder.record(operation, images: images, style: style, title: title); return output
        }
        do { _ = try await service.collage(revisionID: f.saved.revisionID, chapterID: "chapter", assetIDs: [UUID().uuidString]); XCTFail("Unselected asset") }
        catch V4IntegrationError.invalidLocalMedia {}
        do { _ = try await service.collage(revisionID: f.saved.revisionID, chapterID: "chapter", assetIDs: [f.assetID, f.assetID]); XCTFail("Duplicate asset") }
        catch V4IntegrationError.invalidResponse {}
        do { _ = try await service.collage(revisionID: f.saved.revisionID, chapterID: "chapter", assetIDs: Array(repeating: f.assetID, count: 5)); XCTFail("Do not truncate") }
        catch V4IntegrationError.resourceLimit {}
        let calls = await recorder.calls
        XCTAssertTrue(calls.isEmpty)
    }

    func testChangedOriginalDoesNotReachRenderer() async throws {
        let f = try await fixture(); defer { f.cleanup() }
        let source = try await f.store.mediaURL(for: f.saved.assets[0])
        try Data("changed source".utf8).write(to: source)
        let recorder = Recorder(), output = f.output
        let service = f.service { operation, images, style, title in
            await recorder.record(operation, images: images, style: style, title: title); return output
        }
        do { _ = try await service.collage(revisionID: f.saved.revisionID, chapterID: "chapter", assetIDs: [f.assetID]); XCTFail("Changed original") }
        catch V4IntegrationError.invalidLocalMedia {}
        let calls = await recorder.calls
        XCTAssertTrue(calls.isEmpty)
    }

    func testAccountChangeDuringRenderingCannotPublishToOldOrNewAccount() async throws {
        let f = try await fixture(); defer { f.cleanup() }
        let vault = f.vault, output = f.output
        let replacement = V4Credential(token: "replacement-test-token", scope: UUID().uuidString, provider: .email)
        let service = f.service { _, _, _, _ in try vault.save(replacement); return output }
        do { _ = try await service.collage(revisionID: f.saved.revisionID, chapterID: "chapter", assetIDs: [f.assetID]); XCTFail("Obsolete response") }
        catch is CancellationError {}
        XCTAssertEqual(try vault.read(), replacement)
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.root.appendingPathComponent("ShareArtifacts").path))
    }

    func testDeletedLedgerInputCannotPublishAfterRenderCompletes() async throws {
        let f = try await fixture(); defer { f.cleanup() }
        let store = f.store, day = f.saved.assets[0].localDay, output = f.output
        let service = f.service { _, _, _, _ in _ = try await store.deleteAssets(for: day); return output }
        do { _ = try await service.collage(revisionID: f.saved.revisionID, chapterID: "chapter", assetIDs: [f.assetID]); XCTFail("Deleted input") }
        catch V4IntegrationError.invalidLocalMedia {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.root.appendingPathComponent("ShareArtifacts").path))
    }

    func testInvalidOutputIsNotSavedAndCorruptCacheDoesNotTriggerPaidRegeneration() async throws {
        let f = try await fixture(); defer { f.cleanup() }
        let invalid = f.service { _, _, _, _ in Data("not jpeg".utf8) }
        do { _ = try await invalid.collage(revisionID: f.saved.revisionID, chapterID: "chapter", assetIDs: [f.assetID]); XCTFail("Bad output") }
        catch V4IntegrationError.invalidResponse {}
        let recorder = Recorder(), output = f.output
        let service = f.service { operation, images, style, title in
            await recorder.record(operation, images: images, style: style, title: title); return output
        }
        let file = try await service.collage(revisionID: f.saved.revisionID, chapterID: "chapter", assetIDs: [f.assetID])
        try Data("corrupt cache".utf8).write(to: file)
        do { _ = try await service.collage(revisionID: f.saved.revisionID, chapterID: "chapter", assetIDs: [f.assetID]); XCTFail("Corrupt cached output") }
        catch V4IntegrationError.invalidResponse {}
        let calls = await recorder.calls
        XCTAssertEqual(calls.count, 1)
    }

    func testConcurrentIdenticalCommandsShareOneRender() async throws {
        let f = try await fixture(); defer { f.cleanup() }
        let recorder = Recorder(), output = f.output
        let service = f.service { operation, images, style, title in
            await recorder.record(operation, images: images, style: style, title: title)
            try await Task.sleep(for: .milliseconds(50)); return output
        }
        async let first = service.collage(revisionID: f.saved.revisionID, chapterID: "chapter", assetIDs: [f.assetID])
        async let second = service.collage(revisionID: f.saved.revisionID, chapterID: "chapter", assetIDs: [f.assetID])
        let (firstURL, secondURL) = try await (first, second)
        let calls = await recorder.calls
        XCTAssertEqual(firstURL, secondURL)
        XCTAssertEqual(calls.count, 1)
    }

    func testFailedRevisionAndForeignCurrentAccountCannotGenerate() async throws {
        let f = try await fixture(); defer { f.cleanup() }
        let recorder = Recorder(), output = f.output
        let service = f.service { operation, images, style, title in
            await recorder.record(operation, images: images, style: style, title: title); return output
        }
        var failed = f.saved; failed.status = "failed"
        try await f.repository.save(failed)
        do { _ = try await service.collage(revisionID: f.saved.revisionID, chapterID: "chapter", assetIDs: [f.assetID]); XCTFail("Failed revision") }
        catch V4IntegrationError.invalidResponse {}
        try await f.repository.save(f.saved)
        try f.vault.save(.init(token: "other-test-token", scope: UUID().uuidString, provider: .email))
        do { _ = try await service.collage(revisionID: f.saved.revisionID, chapterID: "chapter", assetIDs: [f.assetID]); XCTFail("Foreign account") }
        catch V4IntegrationError.unauthorized {}
        let calls = await recorder.calls
        XCTAssertTrue(calls.isEmpty)
    }
}

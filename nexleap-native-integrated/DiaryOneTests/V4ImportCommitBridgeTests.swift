import Foundation
import XCTest
@testable import DiaryOneInternal

final class V4ImportCommitBridgeTests: XCTestCase {
    private func root() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    private func prepared(_ workspace: RawAssetImportWorkspace, hash: String = String(repeating: "a", count: 64)) throws -> PreparedRawAsset {
        let id = UUID(), name = UUID().uuidString + ".jpg"
        try Data([1]).write(to: workspace.directory.appendingPathComponent(name))
        return PreparedRawAsset(id: id, source: .photoLibraryTest, kind: .photo,
            importedAt: Date(), capturedAt: Date(), captureTimeTrust: .importFallback,
            captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
            sourceAssetIdentifier: nil, location: nil, localDay: LocalDay(rawValue: "2026-11-01"),
            durationSeconds: nil, pixelWidth: 1, pixelHeight: 1, fileSizeBytes: 1,
            contentSHA256: hash, selectionOrder: 0, stagedFilename: name)
    }

    @MainActor func testCommittedBatchRecoversWithoutObservedImportOutcome() async throws {
        let base = root(), scope = UUID().uuidString
        defer { try? FileManager.default.removeItem(at: base) }
        let rawRoot = base.appendingPathComponent("RawAssets"), store = FileRawAssetStore(rootURL: rawRoot)
        let workspace = try await store.beginImport(), input = try prepared(workspace)
        try V4ImportCommitBridge.stage([input], workspace: workspace, scope: scope)
        _ = try await store.commitImport([input], from: workspace)
        // Simulate process exit before SwiftUI observes lastImportOutcome.
        let file = base.appendingPathComponent("registration.json")
        let registration = V4ImportRegistration(scope: scope, file: file)
        let ledger = try await store.snapshot()
        try V4ImportCommitBridge.recover(rawRoot: rawRoot, scope: scope, assets: ledger.assets, registration: registration)
        let restored = V4ImportRegistration(scope: scope, file: file)
        try restored.restore()
        XCTAssertEqual(restored.next()?.day.rawValue, "2026-11-01")
        XCTAssertFalse(FileManager.default.fileExists(atPath: rawRoot.appendingPathComponent("media-batches/\(workspace.id.uuidString)/\(V4ImportCommitBridge.filename)").path))
    }

    @MainActor func testUncommittedMarkerAndHistoricalBatchDoNotRegister() async throws {
        let base = root(), scope = UUID().uuidString
        defer { try? FileManager.default.removeItem(at: base) }
        let rawRoot = base.appendingPathComponent("RawAssets"), store = FileRawAssetStore(rootURL: rawRoot)
        let old = try await store.beginImport(), oldInput = try prepared(old)
        _ = try await store.commitImport([oldInput], from: old) // No cloud receipt.
        let draft = try await store.beginImport(), input = try prepared(draft)
        try V4ImportCommitBridge.stage([input], workspace: draft, scope: scope)
        let registration = V4ImportRegistration(scope: scope, file: base.appendingPathComponent("registration.json"))
        let ledger = try await store.snapshot()
        try V4ImportCommitBridge.recover(rawRoot: rawRoot, scope: scope, assets: ledger.assets, registration: registration)
        XCTAssertFalse(registration.hasPending)
        XCTAssertTrue(FileManager.default.fileExists(atPath: draft.directory.appendingPathComponent(V4ImportCommitBridge.filename).path))
    }

    @MainActor func testOrphanMovedBatchWithoutLedgerIsIgnored() async throws {
        let base = root(), scope = UUID().uuidString
        defer { try? FileManager.default.removeItem(at: base) }
        let rawRoot = base.appendingPathComponent("RawAssets"), store = FileRawAssetStore(rootURL: rawRoot)
        let workspace = try await store.beginImport(), input = try prepared(workspace)
        try V4ImportCommitBridge.stage([input], workspace: workspace, scope: scope)
        let orphan = rawRoot.appendingPathComponent("media-batches/\(workspace.id.uuidString)")
        try FileManager.default.moveItem(at: workspace.directory, to: orphan)
        let registration = V4ImportRegistration(scope: scope, file: base.appendingPathComponent("registration.json"))
        try V4ImportCommitBridge.recover(rawRoot: rawRoot, scope: scope, assets: [], registration: registration)
        XCTAssertFalse(registration.hasPending)
        XCTAssertTrue(FileManager.default.fileExists(atPath: orphan.appendingPathComponent(V4ImportCommitBridge.filename).path))
    }

    @MainActor func testCommitDeduplicationOnlyRegistersAcceptedAssets() async throws {
        let base = root(), scope = UUID().uuidString
        defer { try? FileManager.default.removeItem(at: base) }
        let rawRoot = base.appendingPathComponent("RawAssets"), store = FileRawAssetStore(rootURL: rawRoot)
        let workspace = try await store.beginImport(), first = try prepared(workspace), duplicate = try prepared(workspace)
        try V4ImportCommitBridge.stage([first, duplicate], workspace: workspace, scope: scope)
        let receipt = try await store.commitImport([first, duplicate], from: workspace)
        XCTAssertEqual(receipt.importedAssets.count, 1)
        let registration = V4ImportRegistration(scope: scope, file: base.appendingPathComponent("registration.json"))
        try V4ImportCommitBridge.recover(rawRoot: rawRoot, scope: scope, assets: receipt.importedAssets, registration: registration)
        let ticket = try XCTUnwrap(registration.next())
        try registration.acknowledge(ticket)
        try registration.enqueue(receipt.importedAssets)
        XCTAssertFalse(registration.hasPending) // The receipt contains accepted IDs only.
    }

    @MainActor func testForeignOrCorruptReceiptIsPreservedAndRejected() async throws {
        let base = root(), scope = UUID().uuidString
        defer { try? FileManager.default.removeItem(at: base) }
        let rawRoot = base.appendingPathComponent("RawAssets"), store = FileRawAssetStore(rootURL: rawRoot)
        let workspace = try await store.beginImport(), input = try prepared(workspace)
        try V4ImportCommitBridge.stage([input], workspace: workspace, scope: scope)
        let receipt = try await store.commitImport([input], from: workspace)
        let file = rawRoot.appendingPathComponent("media-batches/\(workspace.id.uuidString)/\(V4ImportCommitBridge.filename)")
        let original = try Data(contentsOf: file)
        let other = UUID().uuidString, foreign = V4ImportRegistration(scope: other, file: base.appendingPathComponent("foreign.json"))
        XCTAssertThrowsError(try V4ImportCommitBridge.recover(rawRoot: rawRoot, scope: other, assets: receipt.importedAssets, registration: foreign))
        XCTAssertEqual(try Data(contentsOf: file), original)
        try Data("broken".utf8).write(to: file)
        let registration = V4ImportRegistration(scope: scope, file: base.appendingPathComponent("registration.json"))
        XCTAssertThrowsError(try V4ImportCommitBridge.recover(rawRoot: rawRoot, scope: scope, assets: receipt.importedAssets, registration: registration))
        XCTAssertFalse(registration.hasPending)
        XCTAssertEqual(try Data(contentsOf: file), Data("broken".utf8))
    }

    @MainActor func testChangedLedgerPathCannotUseReceipt() async throws {
        let base = root(), scope = UUID().uuidString
        defer { try? FileManager.default.removeItem(at: base) }
        let rawRoot = base.appendingPathComponent("RawAssets"), store = FileRawAssetStore(rootURL: rawRoot)
        let workspace = try await store.beginImport(), input = try prepared(workspace)
        try V4ImportCommitBridge.stage([input], workspace: workspace, scope: scope)
        let receipt = try await store.commitImport([input], from: workspace)
        var changed = try XCTUnwrap(receipt.importedAssets.first)
        changed.relativeMediaPath = "media-batches/\(workspace.id.uuidString)/different.jpg"
        let registration = V4ImportRegistration(scope: scope, file: base.appendingPathComponent("registration.json"))
        XCTAssertThrowsError(try V4ImportCommitBridge.recover(rawRoot: rawRoot, scope: scope, assets: [changed], registration: registration))
        XCTAssertFalse(registration.hasPending)
    }

    @MainActor func testFailedRegistrationWriteKeepsMarkerAndRetryFlushesSameReceipt() async throws {
        let base = root(), scope = UUID().uuidString
        defer { try? FileManager.default.removeItem(at: base) }
        let rawRoot = base.appendingPathComponent("RawAssets"), store = FileRawAssetStore(rootURL: rawRoot)
        let workspace = try await store.beginImport(), input = try prepared(workspace)
        try V4ImportCommitBridge.stage([input], workspace: workspace, scope: scope)
        let receipt = try await store.commitImport([input], from: workspace)
        let blocked = base.appendingPathComponent("blocked")
        try Data().write(to: blocked)
        let file = blocked.appendingPathComponent("registration.json")
        let registration = V4ImportRegistration(scope: scope, file: file)
        XCTAssertThrowsError(try V4ImportCommitBridge.recover(rawRoot: rawRoot, scope: scope, assets: receipt.importedAssets, registration: registration))
        let ticket = try XCTUnwrap(registration.next())
        try FileManager.default.removeItem(at: blocked)
        try V4ImportCommitBridge.recover(rawRoot: rawRoot, scope: scope, assets: receipt.importedAssets, registration: registration)
        let restored = V4ImportRegistration(scope: scope, file: file)
        try restored.restore()
        XCTAssertEqual(restored.next()?.version, ticket.version)
    }
}

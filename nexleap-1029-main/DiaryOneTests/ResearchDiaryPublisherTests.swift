import Foundation
import Testing
@testable import DiaryOneInternal

private final class ResearchDiaryPublisherFixtureBundle: NSObject {}

struct ResearchDiaryPublisherTests {
    @Test func visibleResultPreservesCopyMediaOrderAndLocalOriginals() async throws {
        let fixture = try makeFixture("visible")
        defer { fixture.clean() }

        let result = try await fixture.publisher.publish(
            fixture.attempt,
            receipt: fixture.receipt,
            completing: fixture.run
        )

        #expect(result.state == .chapterDay)
        #expect(result.chapters.count == 1)
        #expect(result.ahas.count == 1)
        let source = try #require(fixture.attempt.visibleItems.first { $0.kind == "CHAPTER" })
        let chapter = try #require(result.chapters.first)
        #expect(chapter.title == source.title)
        #expect(chapter.story == source.text)
        #expect(chapter.timeLabel == source.timeLabel)
        #expect(chapter.tagIDs == source.tagIDs)
        #expect(chapter.heroAssetID == source.heroAssetID)
        #expect(chapter.selectedMedia?.map(\.rawAssetID) == source.selectedAssetIDs)
        #expect(chapter.selectedMedia?.map(\.role) == source.selectedMedia.map(\.role))
        #expect(result.moments.allSatisfy { moment in
            fixture.receipt.sourceSnapshots.contains {
                $0.id == moment.rawAssetID && $0.relativeMediaPath == moment.mediaReference
            }
        })
        #expect(chapter.userNote == nil)
    }

    @Test(arguments: [("highlight", DiaryDayState.highlightDay, 0, 1),
                      ("empty", DiaryDayState.emptyDay, 0, 0)])
    func validZeroAndHighlightStatesMapExactly(
        _ name: String,
        _ expectedState: DiaryDayState,
        _ chapterCount: Int,
        _ ahaCount: Int
    ) async throws {
        let fixture = try makeFixture(name)
        defer { fixture.clean() }
        let result = try await fixture.publisher.publish(
            fixture.attempt, receipt: fixture.receipt, completing: fixture.run
        )
        #expect(result.state == expectedState)
        #expect(result.chapters.count == chapterCount)
        #expect(result.ahas.count == ahaCount)
        #expect(!result.moments.isEmpty)
        #expect(Set(result.moments.flatMap { $0.rawAssetIDs ?? [$0.rawAssetID] })
            == Set(fixture.receipt.selectedRawAssetIDs))
    }

    @Test func partialUnresolvedPublishesNoCuratedContentAndRecordsBlockedRun() async throws {
        let fixture = try makeFixture("partial_perception_blocked")
        defer { fixture.clean() }
        let result = try await fixture.publisher.publish(
            fixture.attempt, receipt: fixture.receipt, completing: fixture.run
        )
        #expect(result.state == .pipelineBlocked)
        #expect(result.moments.isEmpty && result.chapters.isEmpty && result.ahas.isEmpty)
        let archive = try await fixture.archive.snapshot()
        #expect(archive.results == [result])
        #expect(archive.runs.count == 1)
        #expect(archive.runs[0].phase == .failed)
        #expect(archive.runs[0].resultID == result.id)
        #expect(archive.runs[0].errorMessage?.contains("blocked") == true)
    }

    @Test func repeatedPublishAndReopenReturnOneIdenticalResult() async throws {
        let firstTime = Date(timeIntervalSince1970: 1_788_566_400)
        let secondTime = firstTime.addingTimeInterval(3600)
        let fixture = try makeFixture("visible", now: { firstTime })
        defer { fixture.clean() }
        let first = try await fixture.publisher.publish(
            fixture.attempt, receipt: fixture.receipt, completing: fixture.run
        )
        let reopened = ResearchDiaryPublisher(
            rawAssetStore: FileRawAssetStore(rootURL: fixture.rawRoot),
            diaryArchive: FileDiaryArchive(rootURL: fixture.archiveRoot),
            now: { secondTime }
        )
        let second = try await reopened.publish(
            fixture.attempt, receipt: fixture.receipt, completing: fixture.run
        )
        let archive = try await FileDiaryArchive(rootURL: fixture.archiveRoot).snapshot()
        #expect(second == first)
        #expect(second.acceptedAt == firstTime)
        #expect(archive.results == [first])
        #expect(archive.runs.count == 1)
    }

    @Test(arguments: ["removed", "mutated", "cross-day"])
    func sourceDriftFailsClosedWithoutDiaryWrite(_ mutation: String) async throws {
        let fixture = try makeFixture("visible")
        defer { fixture.clean() }
        var sources = fixture.receipt.sourceSnapshots
        switch mutation {
        case "removed":
            sources.removeLast()
        case "mutated":
            sources[0].relativeMediaPath += ".changed"
        case "cross-day":
            let changed = sources[0]
            sources[0] = copy(changed, day: LocalDay(rawValue: "2026-09-06"))
        default:
            Issue.record("unknown test mutation")
        }
        try writeLedger(sources, root: fixture.rawRoot)
        await #expect(throws: (any Error).self) {
            try await fixture.publisher.publish(
                fixture.attempt, receipt: fixture.receipt, completing: fixture.run
            )
        }
        #expect(try await fixture.archive.snapshot() == .empty)
    }

    @Test func receiptWhoseOwnSourcesSpanDaysFailsClosed() async throws {
        let original = try makeFixture("visible")
        defer { original.clean() }
        var sources = original.receipt.sourceSnapshots
        sources[0] = copy(sources[0], day: LocalDay(rawValue: "2026-09-06"))
        let receipt = try makeReceipt(
            manifest: original.attempt.request.manifestData,
            revision: .r2,
            sources: sources
        )
        try writeLedger(sources, root: original.rawRoot)
        await #expect(throws: (any Error).self) {
            try await original.publisher.publish(
                original.attempt, receipt: receipt, completing: original.run
            )
        }
        #expect(try await original.archive.snapshot() == .empty)
    }

    @Test func invalidVisibleMediaReferenceNeverReachesPublisher() throws {
        let manifest = try resource("R2_visible_bundle")
        let original = try resource("R2_visible_result")
        var result = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
        let observations = result["observations"] as! [[String: Any]]
        var chapters = result["chapters"] as! [[String: Any]]
        var media = chapters[0]["selected_media"] as! [[String: Any]]
        media[0]["observation_id"] = observations.last!["id"]
        chapters[0]["selected_media"] = media
        result["chapters"] = chapters
        let changed = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
        let adapter = try X02V041ResearchAdapter(revision: .r2)
        let request = try adapter.prepareRequest(
            manifestData: manifest,
            expectedRawAssetIDs: try rawIDs(manifest)
        )
        #expect(throws: (any Error).self) {
            try adapter.admit(resultData: changed, request: request)
        }
    }

    private struct Fixture {
        let root: URL
        let rawRoot: URL
        let archiveRoot: URL
        let receipt: ResearchEvidenceReceipt
        let attempt: X02ResearchAttempt
        let run: DiaryPipelineRun
        let publisher: ResearchDiaryPublisher
        let archive: FileDiaryArchive
        func clean() { try? FileManager.default.removeItem(at: root) }
    }

    private struct ReceiptEnvelope: Codable {
        let schemaVersion: Int
        let revision: ResearchAlgorithmRevision
        let packageID: UUID
        let sessionID: String
        let manifestSHA256: String
        let manifestByteCount: Int
        let sourceSnapshots: [RawAsset]
        let budget: ResearchEvidenceBudget
    }

    private func makeFixture(
        _ name: String,
        now: @escaping @Sendable () -> Date = { Date(timeIntervalSince1970: 1_788_566_400) }
    ) throws -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ResearchDiaryPublisherTests-\(UUID().uuidString)", isDirectory: true)
        let rawRoot = root.appendingPathComponent("raw", isDirectory: true)
        let archiveRoot = root.appendingPathComponent("archive", isDirectory: true)
        let manifest = try resource("R2_\(name)_bundle")
        let adapter = try X02V041ResearchAdapter(revision: .r2)
        let request = try adapter.prepareRequest(manifestData: manifest, expectedRawAssetIDs: rawIDs(manifest))
        let attempt = try adapter.admit(resultData: resource("R2_\(name)_result"), request: request)
        let sources = try sourceSnapshots(manifest: manifest, day: LocalDay(rawValue: "2026-09-05"))
        try writeLedger(sources, root: rawRoot)
        let receipt = try makeReceipt(manifest: manifest, revision: .r2, sources: sources)
        let day = try #require(sources.first?.localDay)
        let run = DiaryPipelineRun(
            id: UUID(), day: day, mode: .x02StagedPreview,
            startedAt: now(), updatedAt: now(), phase: .processing,
            evidenceBundleID: receipt.packageID, remoteJobID: "offline-job",
            resultID: nil, errorMessage: nil
        )
        let archive = FileDiaryArchive(rootURL: archiveRoot)
        return Fixture(
            root: root, rawRoot: rawRoot, archiveRoot: archiveRoot,
            receipt: receipt, attempt: attempt, run: run,
            publisher: ResearchDiaryPublisher(
                rawAssetStore: FileRawAssetStore(rootURL: rawRoot),
                diaryArchive: archive,
                now: now
            ),
            archive: archive
        )
    }

    private func sourceSnapshots(manifest: Data, day: LocalDay) throws -> [RawAsset] {
        let value = try JSONDecoder().decode(ResearchJSONValue.self, from: manifest)
        let base = Date(timeIntervalSince1970: 1_788_566_400)
        return try value.list("assets").enumerated().map { index, asset in
            let id = try X02V041ResearchAdapter.assetUUID(asset.text("asset_id"))
            let kind: RawMediaKind = try asset.text("media_kind") == "VIDEO" ? .video : .photo
            return RawAsset(
                id: id, source: .photoLibraryTest, kind: kind,
                importedAt: base, capturedAt: base.addingTimeInterval(Double(index * 60)),
                captureTimeTrust: .photoLibraryAsset,
                captureTimeZoneIdentifier: "Etc/UTC", captureUTCOffsetMinutes: 0,
                captureTimeZoneSource: .embeddedOffset,
                sourceAssetIdentifier: "fixture-\(id.uuidString.lowercased())",
                location: nil, localDay: day,
                durationSeconds: kind == .video ? 9 : nil,
                pixelWidth: 768, pixelHeight: 1_024,
                fileSizeBytes: Int64(try asset.integer("original_bytes")),
                contentSHA256: try asset.text("original_sha256"), selectionOrder: index,
                relativeMediaPath: "media-batches/fixture/\(id.uuidString.lowercased()).\(try asset.text("original_file_extension"))"
            )
        }
    }

    private func makeReceipt(
        manifest: Data,
        revision: ResearchAlgorithmRevision,
        sources: [RawAsset]
    ) throws -> ResearchEvidenceReceipt {
        let value = try JSONDecoder().decode(ResearchJSONValue.self, from: manifest)
        let sessionID = try value.required("session").text("session_id")
        let packageID = try #require(UUID(uuidString: sessionID))
        let envelope = ReceiptEnvelope(
            schemaVersion: 1, revision: revision, packageID: packageID,
            sessionID: sessionID, manifestSHA256: PinnedResearchSchema.digest(manifest),
            manifestByteCount: manifest.count, sourceSnapshots: sources,
            budget: ResearchEvidenceBudget()
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let receipt = try decoder.decode(ResearchEvidenceReceipt.self, from: encoder.encode(envelope))
        try receipt.validate(manifestData: manifest)
        return receipt
    }

    private func writeLedger(_ sources: [RawAsset], root: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let snapshot = RawAssetLedgerSnapshot(
            schemaVersion: RawAssetLedgerSnapshot.currentSchemaVersion,
            updatedAt: Date(timeIntervalSince1970: 1_788_566_400),
            assets: sources
        )
        try encoder.encode(snapshot).write(
            to: root.appendingPathComponent("raw-asset-ledger.json"), options: .atomic
        )
    }

    private func copy(_ source: RawAsset, day: LocalDay) -> RawAsset {
        RawAsset(
            id: source.id, source: source.source, kind: source.kind,
            importedAt: source.importedAt, capturedAt: source.capturedAt,
            captureTimeTrust: source.captureTimeTrust,
            captureTimeZoneIdentifier: source.captureTimeZoneIdentifier,
            captureUTCOffsetMinutes: source.captureUTCOffsetMinutes,
            captureTimeZoneSource: source.captureTimeZoneSource,
            sourceAssetIdentifier: source.sourceAssetIdentifier,
            location: source.location, localDay: day,
            durationSeconds: source.durationSeconds, pixelWidth: source.pixelWidth,
            pixelHeight: source.pixelHeight, fileSizeBytes: source.fileSizeBytes,
            contentSHA256: source.contentSHA256, selectionOrder: source.selectionOrder,
            relativeMediaPath: source.relativeMediaPath
        )
    }

    private func resource(_ name: String) throws -> Data {
        let url = try #require(
            Bundle(for: ResearchDiaryPublisherFixtureBundle.self)
                .url(forResource: name, withExtension: "json")
        )
        return try Data(contentsOf: url)
    }

    private func rawIDs(_ data: Data) throws -> Set<UUID> {
        let value = try JSONDecoder().decode(ResearchJSONValue.self, from: data)
        return try Set(value.list("assets").map {
            try X02V041ResearchAdapter.assetUUID($0.text("asset_id"))
        })
    }
}

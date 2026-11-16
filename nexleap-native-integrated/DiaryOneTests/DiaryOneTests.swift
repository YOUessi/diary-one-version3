//
//  DiaryOneTests.swift
//  DiaryOneTests
//
//  Created by Gordon Hsing on 2026/8/31.
//

import AVFoundation
import CryptoKit
import Foundation
import Testing
import UIKit
@testable import DiaryOneInternal

struct DiaryOneTests {
    @Test func localDayUsesTheProvidedTimezone() {
        let date = Date(timeIntervalSince1970: 0)
        let utc = LocalDay(date: date, timeZone: TimeZone(secondsFromGMT: 0)!)
        let west = LocalDay(date: date, timeZone: TimeZone(secondsFromGMT: -8 * 3_600)!)

        #expect(utc.rawValue == "1970-01-01")
        #expect(west.rawValue == "1969-12-31")
    }

    @Test func rawAssetImportCommitsAtomicallyAndSkipsExactDuplicates() async throws {
        let root = temporaryDirectory("raw-store")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root)
        let firstWorkspace = try await store.beginImport()
        let filename = "first.jpg"
        let bytes = Data("same-source-bytes".utf8)
        try bytes.write(to: firstWorkspace.directory.appendingPathComponent(filename))
        let digest = sha256(bytes)
        let prepared = preparedAsset(filename: filename, digest: digest, order: 0)

        let first = try await store.commitImport([prepared], from: firstWorkspace)
        #expect(first.importedAssets.count == 1)
        #expect(first.duplicateCount == 0)
        #expect(try await store.snapshot().assets.count == 1)

        let duplicateWorkspace = try await store.beginImport()
        try bytes.write(to: duplicateWorkspace.directory.appendingPathComponent(filename))
        let duplicate = try await store.commitImport(
            [preparedAsset(filename: filename, digest: digest, order: 1)],
            from: duplicateWorkspace
        )
        #expect(duplicate.importedAssets.isEmpty)
        #expect(duplicate.duplicateCount == 1)
        #expect(try await store.snapshot().assets.count == 1)
    }

    @Test func v1RawAssetLedgerMigrationPreservesAcceptedDayAndAddsNoInventedMetadata() async throws {
        let root = temporaryDirectory("raw-store-v1-migration")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let acceptedDay = LocalDay(rawValue: "2025-12-31")
        let capturedAt = ISO8601DateFormatter().date(from: "2026-01-01T00:30:00Z")!
        let legacyAsset = RawAsset(
            id: UUID(),
            source: .photoLibraryTest,
            kind: .photo,
            importedAt: capturedAt,
            capturedAt: capturedAt,
            captureTimeTrust: .embeddedMetadata,
            captureTimeZoneIdentifier: "America/Los_Angeles",
            captureUTCOffsetMinutes: -480,
            localDay: acceptedDay,
            durationSeconds: nil,
            pixelWidth: 1_200,
            pixelHeight: 900,
            fileSizeBytes: 1_024,
            contentSHA256: String(repeating: "a", count: 64),
            selectionOrder: 0,
            relativeMediaPath: "media-batches/legacy/source.jpg"
        )
        let legacySnapshot = RawAssetLedgerSnapshot(
            schemaVersion: 1,
            updatedAt: capturedAt,
            assets: [legacyAsset]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(legacySnapshot).write(
            to: root.appendingPathComponent("raw-asset-ledger.json"),
            options: .atomic
        )

        let migrated = try await FileRawAssetStore(rootURL: root).snapshot()

        #expect(migrated.schemaVersion == RawAssetLedgerSnapshot.currentSchemaVersion)
        #expect(migrated.assets[0].localDay == acceptedDay)
        #expect(migrated.assets[0].capturedAt == capturedAt)
        #expect(migrated.assets[0].captureTimeZoneSource == nil)
        #expect(migrated.assets[0].sourceAssetIdentifier == nil)
        #expect(migrated.assets[0].location == nil)
        let persisted = try #require(
            try JSONSerialization.jsonObject(
                with: Data(contentsOf: root.appendingPathComponent("raw-asset-ledger.json"))
            ) as? [String: Any]
        )
        #expect(persisted["schemaVersion"] as? Int == RawAssetLedgerSnapshot.currentSchemaVersion)
    }

    @Test func photoEvidenceBundleMatchesTheV02PhoneLibraryShape() async throws {
        let root = temporaryDirectory("evidence")
        defer { try? FileManager.default.removeItem(at: root) }
        let rawStore = FileRawAssetStore(rootURL: root.appendingPathComponent("raw"))
        let workspace = try await rawStore.beginImport()
        let filename = "source.jpg"
        let sourceData = try await syntheticJPEG()
        try sourceData.write(to: workspace.directory.appendingPathComponent(filename))
        let day = LocalDay(rawValue: "2026-08-31")
        let capturedAt = ISO8601DateFormatter().date(from: "2026-08-31T08:30:00Z")!
        let prepared = PreparedRawAsset(
            id: UUID(),
            source: .photoLibraryTest,
            kind: .photo,
            importedAt: capturedAt,
            capturedAt: capturedAt,
            captureTimeTrust: .embeddedMetadata,
            captureTimeZoneIdentifier: "UTC",
            captureUTCOffsetMinutes: 0,
            captureTimeZoneSource: .embeddedOffset,
            sourceAssetIdentifier: "fixture-local-photo-identifier",
            location: RawAssetLocation(
                latitude: 37.3317,
                longitude: -122.0307,
                altitudeMeters: 12,
                horizontalAccuracyMeters: 4,
                source: .photoLibraryAsset
            ),
            localDay: day,
            durationSeconds: nil,
            pixelWidth: 1_200,
            pixelHeight: 900,
            fileSizeBytes: Int64(sourceData.count),
            contentSHA256: sha256(sourceData),
            selectionOrder: 0,
            stagedFilename: filename
        )
        let receipt = try await rawStore.commitImport([prepared], from: workspace)
        let builder = AppLibraryEvidenceBuilder(
            archiveRoot: root.appendingPathComponent("evidence"),
            rawAssetStore: rawStore
        )
        let bundle = try await builder.build(day: day, assets: receipt.importedAssets)

        #expect(bundle.manifest.bundleVersion == AppLibraryBundleManifest.version)
        #expect(bundle.manifest.researchOnly)
        #expect(bundle.manifest.assets.count == 1)
        #expect(bundle.manifest.assets[0].frames.count == 1)
        #expect(bundle.manifest.assets[0].evidenceSamplingProfile == "PHOTO_SINGLE_FRAME")
        #expect(bundle.manifest.assets[0].evidenceWindowCount == 1)
        #expect(bundle.manifest.assets[0].frames.allSatisfy { $0.width == 768 && $0.height == 1_024 })
        #expect(bundle.manifest.assets[0].frames.allSatisfy { $0.sha256.count == 64 })
        #expect(FileManager.default.fileExists(atPath: bundle.manifestURL.path))
        let manifestObject = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: bundle.manifestURL)) as? [String: Any]
        )
        let normalization = try #require(manifestObject["normalization"] as? [String: Any])
        #expect(normalization["temporal_transform"] as? String == AppLibraryEvidenceBuilder.evidenceProfileVersion)
        #expect(normalization["evidence_profile_version"] as? String == AppLibraryEvidenceBuilder.evidenceProfileVersion)
        #expect(normalization["jpeg_quality"] == nil)
        #expect(normalization["pipeline_version"] == nil)
        let encodedAssets = try #require(manifestObject["assets"] as? [[String: Any]])
        #expect(encodedAssets.first?["media_source"] as? String == "PHONE_LIBRARY_DAY_TEST")
        #expect(encodedAssets.first?["original_file_extension"] as? String == "jpg")
        #expect(encodedAssets.first?["original_duration_ms"] is NSNull)
        #expect(encodedAssets.first?["source_asset_identifier"] == nil)
        #expect(encodedAssets.first?["location"] == nil)
        #expect(encodedAssets.first?["latitude"] == nil)
        #expect(encodedAssets.first?["longitude"] == nil)
        let encodedManifest = String(decoding: try Data(contentsOf: bundle.manifestURL), as: UTF8.self)
        #expect(!encodedManifest.contains("fixture-local-photo-identifier"))
        #expect(!encodedManifest.contains("37.3317"))
        #expect(!encodedManifest.contains("-122.0307"))
        let encodedFrames = try #require(encodedAssets.first?["frames"] as? [[String: Any]])
        #expect(encodedFrames.count == 1)
        #expect(encodedFrames.allSatisfy { $0.keys.contains("source_timestamp_ms") })
        #expect(encodedFrames.allSatisfy { $0["source_timestamp_ms"] is NSNull })
        #expect(encodedFrames.first?["window_index"] as? Int == 0)
        #expect(encodedFrames.first?["window_count"] as? Int == 1)
        #expect(encodedFrames.first?["sample_role"] as? String == "PHOTO_REPRESENTATIVE")
        #expect(encodedFrames.first?["canonical_offset_ms"] as? Int == 4_500)
        #expect(encodedFrames.first?["byte_count"] == nil)
        for frame in bundle.manifest.assets[0].frames {
            #expect(FileManager.default.fileExists(atPath: bundle.directory.appendingPathComponent(frame.relativePath).path))
        }
    }

    @Test func historicalV01EvidenceManifestStillDecodesAndCanBeDeleted() async throws {
        let root = temporaryDirectory("historical-v01-evidence")
        defer { try? FileManager.default.removeItem(at: root) }
        let archiveRoot = root.appendingPathComponent("evidence")
        let bundleID = UUID()
        let bundleDirectory = archiveRoot.appendingPathComponent(bundleID.uuidString)
        try FileManager.default.createDirectory(at: bundleDirectory, withIntermediateDirectories: true)
        let frameID = "legacy-frame-4500"
        let legacyManifest: [String: Any] = [
            "bundle_version": AppLibraryBundleManifest.historicalVersionV01,
            "research_only": true,
            "session": [
                "session_id": bundleID.uuidString,
                "exported_at": "2026-08-31T08:30:00Z",
                "timezone": "UTC",
                "local_day": "2026-08-31"
            ],
            "device": [
                "device_id": "photo-library-test-device",
                "hardware_revision": "IPHONE_PHOTO_LIBRARY",
                "firmware_version": "NOT_APPLICABLE",
                "sdk_version": "ios-app-library-evidence-v0.1"
            ],
            "normalization": [
                "width": 768,
                "height": 1_024,
                "orientation": "PORTRAIT",
                "aspect_ratio": "3:4",
                "spatial_transform": "CENTER_CROP_ASPECT_FILL",
                "temporal_transform": "NORMALIZED_FRACTIONS_TO_CANONICAL_9S",
                "canonical_frame_offsets_ms": [1_500, 4_500, 7_500],
                "jpeg_quality": 0.84,
                "pipeline_version": "ios-app-library-evidence-v0.1"
            ],
            "assets": [[
                "asset_id": UUID().uuidString,
                "media_kind": "PHOTO",
                "capture_time": "2026-08-31T08:30:00Z",
                "timeline_offset_ms": 0,
                "original_sha256": String(repeating: "a", count: 64),
                "original_bytes": 1_024,
                "original_width": 1_200,
                "original_height": 900,
                "original_duration_ms": NSNull(),
                "logical_asset_duration_ms": 9_000,
                "materialized_video": false,
                "original_included": false,
                "source": "PHOTO_LIBRARY_TEST",
                "capture_time_trust": "EMBEDDED_METADATA",
                "frames": [[
                    "frame_id": frameID,
                    "canonical_offset_ms": 4_500,
                    "source_timestamp_ms": NSNull(),
                    "relative_path": "frames/legacy.jpg",
                    "sha256": String(repeating: "b", count: 64),
                    "width": 768,
                    "height": 1_024,
                    "spatial_transform": "CENTER_CROP_ASPECT_FILL",
                    "byte_count": 321
                ]]
            ]]
        ]
        let data = try JSONSerialization.data(withJSONObject: legacyManifest, options: [.sortedKeys])
        try data.write(to: bundleDirectory.appendingPathComponent("bundle.json"), options: .atomic)

        let decoded = try JSONDecoder().decode(AppLibraryBundleManifest.self, from: data)
        #expect(decoded.bundleVersion == AppLibraryBundleManifest.historicalVersionV01)
        #expect(decoded.normalization.evidenceProfileVersion == nil)
        #expect(decoded.assets[0].evidenceSamplingProfile == nil)
        #expect(decoded.assets[0].frames[0].windowIndex == nil)
        #expect(decoded.assets[0].frames[0].byteCount == 321)

        let builder = AppLibraryEvidenceBuilder(
            archiveRoot: archiveRoot,
            rawAssetStore: FileRawAssetStore(rootURL: root.appendingPathComponent("raw"))
        )
        #expect(try await builder.deleteEvidence(for: LocalDay(rawValue: "2026-08-31")) == 1)
        #expect(!FileManager.default.fileExists(atPath: bundleDirectory.path))
    }

    @Test func durationAwareEvidencePlanHonorsEveryFrozenBoundary() throws {
        let cases: [(durationMS: Int, windows: Int, frames: Int)] = [
            (1, 1, 3),
            (10_000, 1, 3),
            (10_001, 2, 4),
            (30_000, 2, 4),
            (30_001, 4, 8),
            (90_000, 4, 8),
            (90_001, 6, 12)
        ]
        for item in cases {
            let plan = try AppLibraryEvidenceBuilder.samplingPlan(
                mediaKind: .video,
                durationMS: item.durationMS
            )
            #expect(plan.count == item.frames)
            #expect(Set(plan.map(\.windowIndex)).count == item.windows)
            #expect(plan.allSatisfy { $0.windowCount == item.windows })
            #expect(plan.compactMap(\.sourceFraction) == plan.compactMap(\.sourceFraction).sorted())
        }
        let photo = try AppLibraryEvidenceBuilder.samplingPlan(mediaKind: .photo, durationMS: nil)
        #expect(photo.count == 1)
        #expect(photo[0].sampleRole == "PHOTO_REPRESENTATIVE")
        #expect(photo[0].canonicalOffsetMS == 4_500)
    }

    @Test func mixedPhotoAndTwelveSecondVideoBuildsAValidV02EvidenceBundle() async throws {
        let root = temporaryDirectory("mixed-v02-evidence")
        defer { try? FileManager.default.removeItem(at: root) }
        let rawStore = FileRawAssetStore(rootURL: root.appendingPathComponent("raw"))
        let workspace = try await rawStore.beginImport()
        let photoFilename = "source.jpg"
        let videoFilename = "source.mp4"
        let photoData = try await syntheticJPEG(seed: 4)
        try photoData.write(to: workspace.directory.appendingPathComponent(photoFilename))
        let videoURL = workspace.directory.appendingPathComponent(videoFilename)
        try await syntheticVideo(at: videoURL, durationSeconds: 12)
        let videoData = try Data(contentsOf: videoURL)
        let day = LocalDay(rawValue: "2026-08-31")
        let capturedAt = ISO8601DateFormatter().date(from: "2026-08-31T08:30:00Z")!
        let prepared: [PreparedRawAsset] = [
            PreparedRawAsset(
                id: UUID(),
                source: .photoLibraryTest,
                kind: .photo,
                importedAt: capturedAt,
                capturedAt: capturedAt,
                captureTimeTrust: .embeddedMetadata,
                captureTimeZoneIdentifier: "UTC",
                captureUTCOffsetMinutes: 0,
                localDay: day,
                durationSeconds: nil,
                pixelWidth: 1_200,
                pixelHeight: 900,
                fileSizeBytes: Int64(photoData.count),
                contentSHA256: sha256(photoData),
                selectionOrder: 0,
                stagedFilename: photoFilename
            ),
            PreparedRawAsset(
                id: UUID(),
                source: .photoLibraryTest,
                kind: .video,
                importedAt: capturedAt,
                capturedAt: capturedAt.addingTimeInterval(60),
                captureTimeTrust: .embeddedMetadata,
                captureTimeZoneIdentifier: "UTC",
                captureUTCOffsetMinutes: 0,
                localDay: day,
                durationSeconds: 12,
                pixelWidth: 320,
                pixelHeight: 240,
                fileSizeBytes: Int64(videoData.count),
                contentSHA256: sha256(videoData),
                selectionOrder: 1,
                stagedFilename: videoFilename
            )
        ]
        let receipt = try await rawStore.commitImport(prepared, from: workspace)
        let builder = AppLibraryEvidenceBuilder(
            archiveRoot: root.appendingPathComponent("evidence"),
            rawAssetStore: rawStore
        )
        let bundle = try await builder.build(day: day, assets: receipt.importedAssets)
        let photo = try #require(bundle.manifest.assets.first { $0.mediaKind == "PHOTO" })
        let video = try #require(bundle.manifest.assets.first { $0.mediaKind == "VIDEO" })

        #expect(photo.frames.count == 1)
        #expect(video.evidenceWindowCount == 2)
        #expect(video.evidenceSamplingProfile == "VIDEO_MULTI_WINDOW_TWO_PER_WINDOW")
        #expect(video.frames.count == 4)
        #expect(video.frames.map(\.windowIndex) == [0, 0, 1, 1])
        #expect(video.frames.map(\.canonicalOffsetMS) == [1_500, 7_500, 1_500, 7_500])
        let timestamps = video.frames.compactMap(\.sourceTimestampMS)
        #expect(timestamps == timestamps.sorted())
        #expect(Set(timestamps).count == 4)
        #expect(Set(bundle.manifest.assets.flatMap(\.frames).map(\.frameID)).count == 5)

        let wire = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: bundle.manifestURL)) as? [String: Any]
        )
        let wireAssets = try #require(wire["assets"] as? [[String: Any]])
        let wireVideo = try #require(wireAssets.first { $0["media_kind"] as? String == "VIDEO" })
        let wireFrames = try #require(wireVideo["frames"] as? [[String: Any]])
        #expect(wireFrames.count == 4)
        #expect(wireFrames.allSatisfy { $0["window_index"] != nil && $0["sample_role"] != nil })
        #expect(wireFrames.allSatisfy { $0["byte_count"] == nil })
    }

    @Test func localInteractionPreviewCompletesAndArchivesTheSharedPipeline() async throws {
        let root = temporaryDirectory("local-pipeline")
        defer { try? FileManager.default.removeItem(at: root) }
        let rawStore = FileRawAssetStore(rootURL: root.appendingPathComponent("raw"))
        let workspace = try await rawStore.beginImport()
        let filename = "source.jpg"
        let sourceData = try await syntheticJPEG()
        try sourceData.write(to: workspace.directory.appendingPathComponent(filename))
        let day = LocalDay(rawValue: "2026-08-31")
        let capturedAt = ISO8601DateFormatter().date(from: "2026-08-31T08:30:00Z")!
        let prepared = PreparedRawAsset(
            id: UUID(),
            source: .photoLibraryTest,
            kind: .photo,
            importedAt: capturedAt,
            capturedAt: capturedAt,
            captureTimeTrust: .embeddedMetadata,
            captureTimeZoneIdentifier: "UTC",
            captureUTCOffsetMinutes: 0,
            localDay: day,
            durationSeconds: nil,
            pixelWidth: 1_200,
            pixelHeight: 900,
            fileSizeBytes: Int64(sourceData.count),
            contentSHA256: sha256(sourceData),
            selectionOrder: 0,
            stagedFilename: filename
        )
        let receipt = try await rawStore.commitImport([prepared], from: workspace)
        let builder = AppLibraryEvidenceBuilder(
            archiveRoot: root.appendingPathComponent("evidence"),
            rawAssetStore: rawStore
        )
        let bundle = try await builder.build(day: day, assets: receipt.importedAssets)
        let pipeline = LocalInteractionPreviewPipeline()
        let result = try await pipeline.process(
            day: day,
            assets: receipt.importedAssets,
            evidenceBundle: bundle
        )

        let archive = FileDiaryArchive(rootURL: root.appendingPathComponent("archive"))
        let run = DiaryPipelineRun(
            id: UUID(),
            day: day,
            mode: .localInteractionPreview,
            startedAt: capturedAt,
            updatedAt: capturedAt,
            phase: .ready,
            evidenceBundleID: bundle.id,
            remoteJobID: nil,
            resultID: result.id,
            errorMessage: nil
        )
        try await archive.appendResult(result, completing: run)
        let snapshot = try await archive.snapshot()

        #expect(result.pipelineVersion == LocalInteractionPreviewPipeline.pipelineVersion)
        #expect(result.moments.count == 1)
        #expect(result.state == .highlightDay)
        #expect(snapshot.results.count == 1)
        #expect(snapshot.results.first?.id == result.id)
        #expect(snapshot.results.first?.pipelineVersion == result.pipelineVersion)
        #expect(snapshot.runs.count == 1)
        #expect(snapshot.runs.first?.id == run.id)
        #expect(snapshot.runs.first?.phase == .ready)

        let preferencesSuite = "com.nexleap.diaryone.tests.\(UUID().uuidString)"
        defer {
            UserDefaults(suiteName: preferencesSuite)?.removePersistentDomain(forName: preferencesSuite)
        }
        let model = await MainActor.run {
            DiaryOneAppModel(
                rawAssetStore: rawStore,
                diaryArchive: archive,
                evidenceBuilder: builder,
                preferences: UserDefaults(suiteName: preferencesSuite) ?? .standard
            )
        }
        await model.reload()
        await model.deleteDay(day)

        let rawAfterDeletion = try await rawStore.snapshot()
        let archiveAfterDeletion = try await archive.snapshot()
        #expect(rawAfterDeletion.assets.isEmpty)
        #expect(archiveAfterDeletion.results.isEmpty)
        #expect(archiveAfterDeletion.runs.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: bundle.directory.path))
    }

    @MainActor
    @Test func internalLocalGenerationRefreshesTheProductAndRestoresFromDisk() async throws {
        let root = temporaryDirectory("build2-local-product-restore")
        defer { try? FileManager.default.removeItem(at: root) }
        let rawRoot = root.appendingPathComponent("raw")
        let archiveRoot = root.appendingPathComponent("archive")
        let rawStore = FileRawAssetStore(rootURL: rawRoot)
        let archive = FileDiaryArchive(rootURL: archiveRoot)
        let builder = AppLibraryEvidenceBuilder(
            archiveRoot: root.appendingPathComponent("evidence"), rawAssetStore: rawStore
        )
        let day = LocalDay(rawValue: "2026-08-31")
        let capturedAt = ISO8601DateFormatter().date(from: "2026-08-31T08:30:00Z")!
        let workspace = try await rawStore.beginImport()
        var prepared: [PreparedRawAsset] = []
        for index in 0..<2 {
            let data = try syntheticJPEG(seed: index)
            let filename = "synthetic-\(index).jpg"
            try data.write(to: workspace.directory.appendingPathComponent(filename))
            prepared.append(PreparedRawAsset(
                id: UUID(), source: .photoLibraryTest, kind: .photo,
                importedAt: capturedAt,
                capturedAt: capturedAt.addingTimeInterval(Double(index * 60)),
                captureTimeTrust: .embeddedMetadata,
                captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
                localDay: day, durationSeconds: nil, pixelWidth: 1_200, pixelHeight: 900,
                fileSizeBytes: Int64(data.count), contentSHA256: sha256(data),
                selectionOrder: index, stagedFilename: filename
            ))
        }
        _ = try await rawStore.commitImport(prepared, from: workspace)
        let suite = "com.nexleap.diaryone.tests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let model = DiaryOneAppModel(
            rawAssetStore: rawStore, diaryArchive: archive,
            evidenceBuilder: builder, preferences: preferences
        )
        model.pipelineMode = .localInteractionPreview
        let fixedNow = capturedAt.addingTimeInterval(2 * 86_400)
        let store = DiaryPresentationStore(repository: ArchiveDiaryRepository(
            rawAssetStore: rawStore, diaryArchive: archive,
            fixedNow: fixedNow, timeZone: TimeZone(secondsFromGMT: 0)!
        ))
        await model.start()
        await store.start()
        #expect(model.results.isEmpty)
        #expect(store.historyDays.isEmpty)
        let originalRevision = model.productDataRevision

        await model.generateMemory(for: day)
        await store.refresh()

        #expect(model.alert == nil)
        #expect(model.productDataRevision > originalRevision)
        #expect(model.runs.allSatisfy { $0.mode == .localInteractionPreview && $0.remoteJobID == nil })
        let generated = try #require(model.latestResult(for: day))
        #expect(generated.pipelineVersion == LocalInteractionPreviewPipeline.pipelineVersion)
        let projected = try #require(store.historyDays.first)
        #expect(projected.id == day.rawValue)
        #expect(projected.items.count == 1)
        guard case let .chapter(chapter) = try #require(projected.items.first) else {
            Issue.record("Two generated photos should produce one local-preview Chapter.")
            return
        }
        #expect(chapter.title == generated.chapters.first?.title)
        let heroURL = try #require(chapter.heroMedia?.url)
        #expect(heroURL.isFileURL)
        #expect(FileManager.default.fileExists(atPath: heroURL.path))

        // New instances read persisted state; nothing is seeded into Product UI.
        let restoredStore = DiaryPresentationStore(repository: ArchiveDiaryRepository(
            rawAssetStore: FileRawAssetStore(rootURL: rawRoot),
            diaryArchive: FileDiaryArchive(rootURL: archiveRoot),
            fixedNow: fixedNow, timeZone: TimeZone(secondsFromGMT: 0)!
        ))
        await restoredStore.start()
        #expect(restoredStore.historyDays == store.historyDays)
        #expect(restoredStore.calendarActivities[day.rawValue] == .memory)
    }

    @Test func deletingADayRemovesFailedRunWithoutAResult() async throws {
        let root = temporaryDirectory("failed-run-delete")
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = FileDiaryArchive(rootURL: root)
        let day = LocalDay(rawValue: "2026-08-31")
        let run = DiaryPipelineRun(
            id: UUID(),
            day: day,
            mode: .x01Research,
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_010),
            phase: .failed,
            evidenceBundleID: nil,
            remoteJobID: nil,
            resultID: nil,
            errorMessage: "Expected research failure"
        )
        try await archive.upsertRun(run)

        let removedResults = try await archive.deleteResults(for: day)
        let snapshot = try await archive.snapshot()

        #expect(removedResults == 0)
        #expect(snapshot.results.isEmpty)
        #expect(snapshot.runs.isEmpty)
    }

    @Test func x01V118HealthRequiresTheExactResearchIdentity() async throws {
        let client = X01ResearchPipelineClient()
        let valid = try jsonData([
            "status": "ok",
            "schemaVersion": X01ResearchPipelineClient.schemaVersion,
            "experiment": X01ResearchPipelineClient.experiment,
            "experimental": true,
            "leaderboardEligible": false,
            "modelReady": true,
            "provider": "alibaba_model_studio",
            "model": "qwen3-vl-flash-2026-01-22",
            "maxAssets": 24
        ])
        let health = try await client.admitHealthResponse(valid)
        #expect(health.modelReady)
        #expect(health.maximumAssets == 24)

        let wrongExperiment = try jsonData([
            "status": "ok",
            "schemaVersion": X01ResearchPipelineClient.schemaVersion,
            "experiment": "ANOTHER_EXPERIMENT",
            "experimental": true,
            "leaderboardEligible": false,
            "modelReady": true,
            "provider": "alibaba_model_studio",
            "model": "qwen3-vl-flash-2026-01-22",
            "maxAssets": 24
        ])
        var rejected = false
        do {
            _ = try await client.admitHealthResponse(wrongExperiment)
        } catch X01ResearchClientError.unexpectedHealthContract {
            rejected = true
        }
        #expect(rejected)
    }

    @Test func x01V118AdmissionPreservesGroundedTraceAndArchiveRoundTrips() async throws {
        let fixture = try await x01AdmissionFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let payload = try x01Payload(for: fixture)
        let data = try jsonData(payload)
        let health = x01Health()
        let client = X01ResearchPipelineClient()
        let result = try await client.admitResultResponse(
            data,
            bundle: fixture.bundle,
            rawAssets: fixture.assets,
            verifiedHealth: health
        )

        #expect(result.state == .chapterDay)
        #expect(result.revisionID == sha256(data))
        #expect(result.researchObservations?.count == 1)
        #expect(result.chapters.first?.claims?.count == 1)
        #expect(result.researchTrace?.provider == health.provider)
        #expect(result.researchTrace?.modelCalls == 1)
        #expect(result.researchTrace?.originalsUploaded == 0)
        #expect(result.researchTrace?.responseSHA256 == sha256(data))

        let archive = FileDiaryArchive(rootURL: fixture.root.appendingPathComponent("archive"))
        let run = DiaryPipelineRun(
            id: UUID(),
            day: fixture.bundle.day,
            mode: .x01Research,
            startedAt: Date(),
            updatedAt: Date(),
            phase: .ready,
            evidenceBundleID: fixture.bundle.id,
            remoteJobID: result.researchTrace?.requestID,
            resultID: result.id,
            errorMessage: nil
        )
        try await archive.appendResult(result, completing: run)
        let restored = try await archive.snapshot()
        #expect(restored.results.first?.researchTrace?.responseSHA256 == sha256(data))
        #expect(restored.results.first?.researchObservations?.first?.rawAssetID == fixture.assets[0].id)
        #expect(restored.runs.first?.remoteJobID == result.researchTrace?.requestID)
    }

    @Test func x01V118AdmissionRejectsContractMutations() async throws {
        let fixture = try await x01AdmissionFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let rejectionCases = try x01RejectionPayloads(for: fixture)
        let client = X01ResearchPipelineClient()
        let health = x01Health()

        for (name, data) in rejectionCases {
            var rejected = false
            var unexpectedError: String?
            do {
                _ = try await client.admitResultResponse(
                    data,
                    bundle: fixture.bundle,
                    rawAssets: fixture.assets,
                    verifiedHealth: health
                )
            } catch is X01ResearchClientError {
                rejected = true
            } catch {
                unexpectedError = error.localizedDescription
            }
            #expect(unexpectedError == nil, "Unexpected error for \(name): \(unexpectedError ?? "none")")
            #expect(rejected, "Expected App admission to reject \(name)")
        }
    }

    @Test func x02V03HealthRequiresTheExactSemanticHandshake() async throws {
        let client = X02StagedPipelineClient()
        let valid = try jsonData(x02HealthPayload())
        let health = try await client.admitHealthResponse(valid)

        #expect(health.modelReady)
        #expect(health.provider == "alibaba_model_studio")
        #expect(health.maximumAssets == 240)

        var wrongPipeline = x02HealthPayload()
        wrongPipeline["pipelineVersion"] = "X01_HISTORICAL"
        var rejectedWrongPipeline = false
        do {
            _ = try await client.admitHealthResponse(try jsonData(wrongPipeline))
        } catch X02StagedClientError.unexpectedHealthContract {
            rejectedWrongPipeline = true
        }
        #expect(rejectedWrongPipeline)

        var wrongSemanticContract = x02HealthPayload()
        wrongSemanticContract["observationSemanticContractSHA256"] = String(repeating: "0", count: 64)
        var rejectedWrongSemanticContract = false
        do {
            _ = try await client.admitHealthResponse(try jsonData(wrongSemanticContract))
        } catch X02StagedClientError.unexpectedHealthContract {
            rejectedWrongSemanticContract = true
        }
        #expect(rejectedWrongSemanticContract)

        var fixtureProvider = x02HealthPayload()
        fixtureProvider["provider"] = "fixture"
        var rejectedFixtureProvider = false
        do {
            _ = try await client.admitHealthResponse(try jsonData(fixtureProvider))
        } catch X02StagedClientError.unexpectedHealthContract {
            rejectedFixtureProvider = true
        }
        #expect(rejectedFixtureProvider)
    }

    @Test func x02V03AdmissionPreservesStagedLineageDegradationAndArchiveRoundTrips() async throws {
        let fixture = try await x02AdmissionFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let payload = try x02Payload(for: fixture)
        let data = try jsonData(payload)
        let client = X02StagedPipelineClient()
        let result = try await client.admitResultResponse(
            data,
            bundle: fixture.bundle,
            rawAssets: fixture.assets,
            verifiedHealth: x02Health()
        )

        #expect(result.state == .chapterDay)
        #expect(result.revisionID == sha256(data))
        #expect(result.pipelineVersion == X02StagedPipelineClient.pipelineVersion)
        #expect(result.stagedObservations?.count == 3)
        #expect(result.stagedObservations?.first?.status == .partial)
        #expect(result.stagedObservations?.first?.degradedFields?.count == 1)
        #expect(result.moments.count == 1)
        #expect(result.moments.first?.rawAssetIDs?.count == 3)
        #expect(result.chapters.count == 1)
        #expect(result.chapters.first?.selectedMedia?.count == 3)
        #expect(result.chapters.first?.groundedClaims?.count == 3)
        #expect(result.chapters.first?.evidenceSupport == .strong)
        #expect(result.stagedTrace?.provider == "alibaba_model_studio")
        #expect(result.stagedTrace?.modelCalls == 1)
        #expect(result.stagedTrace?.originalsUploaded == 0)
        #expect(result.stagedTrace?.s13Status == "NOT_EXECUTED_IN_WEB_PREVIEW")
        #expect(result.stagedTrace?.fieldDegradationContractVersion == X02StagedPipelineClient.fieldDegradationContractVersion)
        #expect(result.stagedTrace?.evaluationRunMode == X02StagedPipelineClient.evaluationRunMode)
        #expect(result.stagedTrace?.crossRunSemanticCacheUsed == false)
        #expect(result.stagedTrace?.inputBundleVersion == X02StagedPipelineClient.appLibraryBundleVersion)
        #expect(result.stagedTrace?.evidenceProfileVersion == X02StagedPipelineClient.phoneTestEvidenceProfileVersion)
        #expect(result.stagedTrace?.decisionCounts.fieldDegradedObservationCount == 1)
        #expect(
            result.stagedTrace?.observationSemanticContractVersion
                == X02StagedPipelineClient.observationSemanticContractVersion
        )
        #expect(
            result.stagedTrace?.observationSemanticContractSHA256
                == X02StagedPipelineClient.observationSemanticContractSHA256
        )
        #expect(result.stagedTrace?.decisionTraceJSON.isEmpty == false)
        #expect(result.stagedTrace?.responseSHA256 == sha256(data))

        let archive = FileDiaryArchive(rootURL: fixture.root.appendingPathComponent("archive"))
        let run = DiaryPipelineRun(
            id: UUID(),
            day: fixture.bundle.day,
            mode: .x02StagedPreview,
            startedAt: Date(),
            updatedAt: Date(),
            phase: .ready,
            evidenceBundleID: fixture.bundle.id,
            remoteJobID: result.stagedTrace?.runID,
            resultID: result.id,
            errorMessage: nil
        )
        try await archive.appendResult(result, completing: run)
        let restored = try await archive.snapshot()

        #expect(restored.results.first?.stagedObservations?.count == 3)
        #expect(restored.results.first?.stagedObservations?.first?.degradedFields?.count == 1)
        #expect(restored.results.first?.chapters.first?.selectedMedia?.count == 3)
        #expect(restored.results.first?.stagedTrace?.decisionTraceSHA256 == result.stagedTrace?.decisionTraceSHA256)
        #expect(restored.results.first?.stagedTrace?.responseSHA256 == sha256(data))
        #expect(restored.runs.first?.mode == .x02StagedPreview)
        #expect(restored.runs.first?.remoteJobID == result.stagedTrace?.runID)
    }

    @Test func x02V03PipelineBlockedRemainsDistinctFromEmptyDay() async throws {
        let fixture = try await x02AdmissionFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        var payload = try x02Payload(for: fixture)
        payload["output_mode"] = "PIPELINE_BLOCKED"
        payload["chapters"] = []
        var decisionTrace = payload["decision_trace"] as! [String: Any]
        let chapterCandidates = decisionTrace["chapter_candidates"] as! [[String: Any]]
        let candidateID = chapterCandidates[0]["candidate_id"] as! String
        decisionTrace["blocked_memories"] = [[
            "candidate_id": candidateID,
            "reason_codes": ["WRITER_BLOCKED"]
        ]]
        var counts = decisionTrace["counts"] as! [String: Any]
        counts["published_preview_chapter_count"] = 0
        decisionTrace["counts"] = counts
        payload["decision_trace"] = decisionTrace

        let client = X02StagedPipelineClient()
        let result = try await client.admitResultResponse(
            try jsonData(payload),
            bundle: fixture.bundle,
            rawAssets: fixture.assets,
            verifiedHealth: x02Health()
        )

        #expect(result.state == .pipelineBlocked)
        #expect(result.state != .emptyDay)
        #expect(result.chapters.isEmpty)
        #expect(result.ahas.isEmpty)
        #expect(result.stagedTrace?.decisionCounts.selectedChapterCountBeforeWriter == 1)
        #expect(result.stagedTrace?.decisionCounts.publishedPreviewChapterCount == 0)
    }

    @Test func x02V02ArchivedResultStillDecodesAfterV03HandshakeUpgrade() async throws {
        let fixture = try await x02AdmissionFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let client = X02StagedPipelineClient()
        let current = try await client.admitResultResponse(
            try jsonData(x02Payload(for: fixture)),
            bundle: fixture.bundle,
            rawAssets: fixture.assets,
            verifiedHealth: x02Health()
        )

        var encoded = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(current)
        ) as! [String: Any]
        encoded["pipelineVersion"] = X02StagedPipelineClient.historicalX02V02PipelineVersion
        var historicalObservations = encoded["stagedObservations"] as! [[String: Any]]
        for index in historicalObservations.indices {
            historicalObservations[index].removeValue(forKey: "degradedFields")
        }
        encoded["stagedObservations"] = historicalObservations
        var historicalTrace = encoded["stagedTrace"] as! [String: Any]
        historicalTrace.removeValue(forKey: "fieldDegradationContractVersion")
        historicalTrace.removeValue(forKey: "fieldDegradationContractSHA256")
        historicalTrace.removeValue(forKey: "evaluationRunMode")
        historicalTrace.removeValue(forKey: "crossRunSemanticCacheUsed")
        historicalTrace.removeValue(forKey: "inputBundleVersion")
        historicalTrace.removeValue(forKey: "evidenceProfileVersion")
        var historicalCounts = historicalTrace["decisionCounts"] as! [String: Any]
        historicalCounts.removeValue(forKey: "fieldDegradedObservationCount")
        historicalCounts.removeValue(forKey: "insufficientEvidenceObservationCount")
        historicalCounts.removeValue(forKey: "failedObservationCount")
        historicalTrace["decisionCounts"] = historicalCounts
        encoded["stagedTrace"] = historicalTrace
        let historical = try JSONDecoder().decode(
            DiaryDayResult.self,
            from: JSONSerialization.data(withJSONObject: encoded, options: [.sortedKeys])
        )

        #expect(historical.pipelineVersion == X02StagedPipelineClient.historicalX02V02PipelineVersion)
        #expect(historical.stagedTrace?.observationSemanticContractVersion == X02StagedPipelineClient.observationSemanticContractVersion)
        #expect(historical.stagedTrace?.fieldDegradationContractVersion == nil)
        #expect(historical.stagedTrace?.evaluationRunMode == nil)
        #expect(historical.stagedObservations?.first?.degradedFields == nil)

        let archive = FileDiaryArchive(rootURL: fixture.root.appendingPathComponent("v02-archive"))
        let run = DiaryPipelineRun(
            id: UUID(),
            day: historical.day,
            mode: .x02StagedPreview,
            startedAt: Date(),
            updatedAt: Date(),
            phase: .ready,
            evidenceBundleID: fixture.bundle.id,
            remoteJobID: historical.stagedTrace?.runID,
            resultID: historical.id,
            errorMessage: nil
        )
        try await archive.appendResult(historical, completing: run)
        let restored = try await archive.snapshot()

        #expect(restored.results.first?.pipelineVersion == X02StagedPipelineClient.historicalX02V02PipelineVersion)
        #expect(restored.results.first?.stagedTrace?.fieldDegradationContractVersion == nil)
    }

    @Test func x02V03AdmissionRejectsContractMutations() async throws {
        let fixture = try await x02AdmissionFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let rejectionCases = try x02RejectionPayloads(for: fixture)
        let client = X02StagedPipelineClient()

        for (name, data) in rejectionCases {
            var rejected = false
            var unexpectedError: String?
            do {
                _ = try await client.admitResultResponse(
                    data,
                    bundle: fixture.bundle,
                    rawAssets: fixture.assets,
                    verifiedHealth: x02Health()
                )
            } catch is X02StagedClientError {
                rejected = true
            } catch {
                unexpectedError = error.localizedDescription
            }
            #expect(unexpectedError == nil, "Unexpected error for \(name): \(unexpectedError ?? "none")")
            #expect(rejected, "Expected X02 App admission to reject \(name)")
        }
    }

    @Test func historicalCloudModesRemainDecodableButOnlyTheConfirmedJobIsSelectable() throws {
        #expect(MemoryPipelineMode.allCases == [.localInteractionPreview, .cloudJobR2])

        for mode in [MemoryPipelineMode.x01Research, .x02StagedPreview] {
            let historical = try JSONEncoder().encode(mode)
            let decoded = try JSONDecoder().decode(MemoryPipelineMode.self, from: historical)
            #expect(decoded == mode)
            #expect(!MemoryPipelineMode.allCases.contains(mode))
        }
    }

    private struct X02AdmissionFixture {
        let root: URL
        let bundle: AppLibraryEvidenceBundle
        let assets: [RawAsset]
    }

    private func x02AdmissionFixture() async throws -> X02AdmissionFixture {
        let root = temporaryDirectory("x02-admission")
        let rawStore = FileRawAssetStore(rootURL: root.appendingPathComponent("raw"))
        let workspace = try await rawStore.beginImport()
        let day = LocalDay(rawValue: "2026-08-31")
        let baseDate = ISO8601DateFormatter().date(from: "2026-08-31T08:30:00Z")!
        var prepared: [PreparedRawAsset] = []

        for index in 0..<3 {
            let filename = "x02-source-\(index + 1).jpg"
            let sourceData = try await syntheticJPEG(seed: index + 1)
            try sourceData.write(to: workspace.directory.appendingPathComponent(filename))
            let capturedAt = baseDate.addingTimeInterval(Double(index * 60))
            prepared.append(PreparedRawAsset(
                id: UUID(),
                source: .photoLibraryTest,
                kind: .photo,
                importedAt: capturedAt,
                capturedAt: capturedAt,
                captureTimeTrust: .embeddedMetadata,
                captureTimeZoneIdentifier: "UTC",
                captureUTCOffsetMinutes: 0,
                localDay: day,
                durationSeconds: nil,
                pixelWidth: 1_200,
                pixelHeight: 900,
                fileSizeBytes: Int64(sourceData.count),
                contentSHA256: sha256(sourceData),
                selectionOrder: index,
                stagedFilename: filename
            ))
        }

        let receipt = try await rawStore.commitImport(prepared, from: workspace)
        let builder = AppLibraryEvidenceBuilder(
            archiveRoot: root.appendingPathComponent("evidence"),
            rawAssetStore: rawStore
        )
        let bundle = try await builder.build(day: day, assets: receipt.importedAssets)
        return X02AdmissionFixture(root: root, bundle: bundle, assets: receipt.importedAssets)
    }

    private func x02Health() -> X02HealthStatus {
        X02HealthStatus(
            provider: "alibaba_model_studio",
            model: "qwen3-vl-flash-2026-01-22",
            maximumAssets: 240,
            modelReady: true
        )
    }

    private func x02HealthPayload() -> [String: Any] {
        [
            "status": "ok",
            "schemaVersion": X02StagedPipelineClient.schemaVersion,
            "experiment": X02StagedPipelineClient.experiment,
            "experimental": true,
            "leaderboardEligible": false,
            "productionReady": false,
            "modelReady": true,
            "provider": "alibaba_model_studio",
            "model": "qwen3-vl-flash-2026-01-22",
            "maxAssets": 240,
            "previewPath": X02StagedPipelineClient.previewPath,
            "runSidecarPath": X02StagedPipelineClient.sidecarPath,
            "observationSemanticContractVersion": X02StagedPipelineClient.observationSemanticContractVersion,
            "observationSemanticContractSHA256": X02StagedPipelineClient.observationSemanticContractSHA256,
            "fieldDegradationContractVersion": X02StagedPipelineClient.fieldDegradationContractVersion,
            "fieldDegradationContractSHA256": X02StagedPipelineClient.fieldDegradationContractSHA256,
            "evaluationRunMode": X02StagedPipelineClient.evaluationRunMode,
            "crossRunSemanticCacheUsed": false,
            "appLibraryBundleVersion": X02StagedPipelineClient.appLibraryBundleVersion,
            "phoneTestEvidenceProfileVersion": X02StagedPipelineClient.phoneTestEvidenceProfileVersion,
            "historicalX01": [
                "schemaVersion": X02StagedPipelineClient.historicalX01SchemaVersion,
                "previewPath": "/x01/v0.1/preview",
                "runSidecarPath": "/x01/v0.1/run-sidecar",
                "executionMode": "HISTORICAL_COMPATIBILITY_BRIDGE"
            ],
            "maxSidecarBytes": 1_048_576,
            "runAuditEnabled": true,
            "failedRunAuditEnabled": true,
            "granularObservationValidation": true,
            "fieldLevelObservationDegradation": true,
            "durationAwarePhoneTestEvidence": true,
            "contractBasis": X02StagedPipelineClient.contractBasis,
            "executionMode": X02StagedPipelineClient.healthExecutionMode,
            "pipelineVersion": X02StagedPipelineClient.pipelineVersion,
            "stagedRealMediaPreviewImplemented": true,
            "fullStagedPipelineImplemented": false,
            "s13Executed": false
        ]
    }

    private func x02Payload(for fixture: X02AdmissionFixture) throws -> [String: Any] {
        let manifestAssets = fixture.bundle.manifest.assets
        let momentID = UUID().uuidString
        let chapterID = UUID().uuidString
        let chapterCandidateID = UUID().uuidString
        let requestID = UUID().uuidString
        let runID = UUID().uuidString
        var observations: [[String: Any]] = []
        var observationIDs: [String] = []
        var assetIDs: [String] = []
        var sourceAssetIDs: [String] = []
        var middleFrameIDs: [String] = []
        var facts: [[String: Any]] = []
        var selectedMedia: [[String: Any]] = []
        var observationRoles: [[String: Any]] = []
        var evidenceSelection: [[String: Any]] = []

        for (index, asset) in manifestAssets.enumerated() {
            let observationID = UUID().uuidString
            let factID = UUID().uuidString
            let middle = try #require(asset.frames.min {
                abs($0.canonicalOffsetMS - 4_500) < abs($1.canonicalOffsetMS - 4_500)
            })
            let fact: [String: Any] = [
                "fact_id": factID,
                "text": "Grounded test fact \(index + 1).",
                "evidence_frame_ids": [middle.frameID],
                "support_grade": "STRONG"
            ]
            let degradedFields: [[String: Any]] = index == 0
                ? [[
                    "json_field_path": "$.observations[*].subject_codes[0]",
                    "validation_rule_id": "X02V03_ENUM_LIST_VALUE_DROPPED",
                    "action": "DROP_ONLY_INVALID_LIST_ENTRY",
                    "original_value_sentinel": "<OUTSIDE_CLOSED_VOCABULARY>"
                ]]
                : []
            observations.append([
                "id": observationID,
                "asset_id": asset.assetID,
                "source_asset_id": asset.assetID,
                "media_kind": asset.mediaKind,
                "status": index == 0 ? "PARTIAL" : "OBSERVED",
                "facts": [fact],
                "setting_code": "TEST_SETTING",
                "activity_code": "OBSERVING",
                "episode_code": "TEST_EPISODE",
                "subject_codes": ["TEST_SUBJECT"],
                "motifs": ["test_motif"],
                "event_kind": "NONE",
                "event_salience": "NONE",
                "quality_score": 0.9,
                "limitations": [],
                "degraded_fields": degradedFields,
                "evidence_frame_ids": [middle.frameID]
            ])
            observationIDs.append(observationID)
            assetIDs.append(asset.assetID)
            sourceAssetIDs.append(asset.assetID)
            middleFrameIDs.append(middle.frameID)
            facts.append(fact)
            selectedMedia.append([
                "asset_id": asset.assetID,
                "source_asset_id": asset.assetID,
                "observation_id": observationID,
                "role": index == 0 ? "HERO" : "SUPPORT",
                "media_kind": asset.mediaKind,
                "preview_format": "PHOTO_EVIDENCE",
                "evidence_frame_ids": [middle.frameID],
                "quality_score": 0.9,
                "motifs": ["test_motif"]
            ])
            observationRoles.append([
                "observation_id": observationID,
                "source_asset_id": asset.assetID,
                "role": "KEEP",
                "reason_code": "CONTRACT_TEST"
            ])
            evidenceSelection.append([
                "selection_order": index,
                "source_asset_id": asset.assetID,
                "asset_id": asset.assetID,
                "frame_id": middle.frameID,
                "media_kind": asset.mediaKind,
                "window_index": middle.windowIndex!,
                "window_count": middle.windowCount!,
                "sample_role": middle.sampleRole!,
                "canonical_offset_ms": middle.canonicalOffsetMS,
                "source_timestamp_ms": middle.sourceTimestampMS.map { $0 as Any } ?? NSNull(),
                "reason_code": "PHOTO_SINGLE_MIDDLE_FRAME"
            ])
        }

        let uploadedBytes = manifestAssets
            .flatMap(\.frames)
            .reduce(0) { $0 + Int($1.byteCount) }
        let modelEvidenceBytes = manifestAssets.reduce(0) { total, asset in
            let middle = asset.frames.min {
                abs($0.canonicalOffsetMS - 4_500) < abs($1.canonicalOffsetMS - 4_500)
            }!
            return total + Int(middle.byteCount)
        }
        let deterministicMetricStages = [
            "S00_S02_BUNDLE_LOAD",
            "S04_DETERMINISTIC_VALIDATION",
            "S05_S07_STRUCTURE_PROPOSAL",
            "S03_S07_DETERMINISTIC_STRUCTURE",
            "S08_S09_SET_SELECTION",
            "S10_MEDIA_EDITORIAL",
            "S11_DETERMINISTIC_VALIDATION",
            "S12_FINAL_VALIDATION"
        ]
        var stageMetrics = deterministicMetricStages.map { stage in
            [
                "stage": stage,
                "duration_ms": 1.0,
                "model_calls": 0,
                "input_tokens": 0,
                "output_tokens": 0,
                "estimated_cost_usd": 0.0
            ] as [String: Any]
        }
        stageMetrics.insert([
            "stage": "S04_PERCEPTION_BATCH_001",
            "duration_ms": 10.0,
            "model_calls": 1,
            "input_tokens": 100,
            "output_tokens": 50,
            "estimated_cost_usd": 0.001,
            "provider": "alibaba_model_studio",
            "model": "qwen3-vl-flash-2026-01-22",
            "request_id": requestID,
            "model_frame_count": middleFrameIDs.count,
            "pricing_basis": "contract-test"
        ], at: 1)
        let stageStatuses = [
            "S00_S02_INTAKE",
            "S04_OBSERVATION_LITE",
            "S03_S05_CONTINUITY_BOUNDARY",
            "S06_ROLE_ASSIGNMENT",
            "S07_CANDIDATE_GENERATION",
            "S08_S09_EDITORIAL_SET",
            "S10_MEDIA_EDITORIAL",
            "S11_GROUNDED_NARRATIVE",
            "S12_FINAL_VALIDATION",
            "S13_HQ_EXPORT"
        ].map { stage in
            [
                "stage": stage,
                "status": stage == "S13_HQ_EXPORT" ? "NOT_EXECUTED" : "COMPLETED",
                "reason_codes": ["CONTRACT_TEST"]
            ] as [String: Any]
        }
        let moment: [String: Any] = [
            "id": momentID,
            "sequence_index": 0,
            "observation_ids": observationIDs,
            "asset_ids": assetIDs,
            "source_asset_ids": sourceAssetIDs,
            "episode_codes": ["TEST_EPISODE"],
            "setting_codes": ["TEST_SETTING"],
            "activity_codes": ["OBSERVING"],
            "roles": Array(repeating: "KEEP", count: observationIDs.count),
            "time_label": "Morning"
        ]
        let chapter: [String: Any] = [
            "id": chapterID,
            "candidate_id": chapterCandidateID,
            "title": "A Grounded Test Morning",
            "time_label": "Morning",
            "story": "Three submitted test scenes form one grounded staged-preview chapter.",
            "tags": ["Test"],
            "moment_ids": [momentID],
            "hero_asset_id": assetIDs[0],
            "selected_media": selectedMedia,
            "evidence_support": "STRONG",
            "evidence_frame_ids": middleFrameIDs,
            "claims": facts,
            "publication_status": "STAGED_PREVIEW_VALIDATED"
        ]
        let decisionTrace: [String: Any] = [
            "trace_type": "AUDITABLE_STAGE_DECISION_EVIDENCE",
            "contains_hidden_reasoning": false,
            "scope_note": "Contract-test stage evidence without hidden reasoning.",
            "stage_statuses": stageStatuses,
            "evidence_selection": [
                "strategy": "PHOTO_ONE_FRAME_VIDEO_DURATION_AWARE_WINDOWS_IN_BALANCED_ASSET_BATCHES",
                "input_order_bias_prevention": true,
                "selected": evidenceSelection
            ],
            "observation_candidates": [],
            "boundary_edges": [],
            "observation_roles": observationRoles,
            "chapter_candidates": [[
                "candidate_id": chapterCandidateID,
                "validation_status": "PASSED",
                "selection_status": "SELECTED"
            ]],
            "aha_candidates": [],
            "chapter_set_selection": ["selected_candidate_ids": [chapterCandidateID]],
            "aha_set_selection": ["selected_candidate_ids": []],
            "s10_chapter_media": [],
            "s10_aha_media": [],
            "writer_items": [],
            "blocked_memories": [],
            "counts": [
                "asset_count": assetIDs.count,
                "accepted_observation_count": observations.count,
                "field_degraded_observation_count": 1,
                "insufficient_evidence_observation_count": 0,
                "failed_observation_count": 0,
                "moment_count": 1,
                "chapter_candidate_count": 1,
                "selected_chapter_count_before_writer": 1,
                "published_preview_chapter_count": 1,
                "aha_candidate_count": 0,
                "selected_aha_count_before_writer": 0,
                "published_preview_aha_count": 0
            ]
        ]

        return [
            "schema_version": X02StagedPipelineClient.schemaVersion,
            "experiment": X02StagedPipelineClient.experiment,
            "experimental": true,
            "leaderboard_eligible": false,
            "production_ready": false,
            "observation_semantic_contract_version": X02StagedPipelineClient.observationSemanticContractVersion,
            "observation_semantic_contract_sha256": X02StagedPipelineClient.observationSemanticContractSHA256,
            "field_degradation_contract_version": X02StagedPipelineClient.fieldDegradationContractVersion,
            "field_degradation_contract_sha256": X02StagedPipelineClient.fieldDegradationContractSHA256,
            "evaluation_run_mode": X02StagedPipelineClient.evaluationRunMode,
            "cross_run_semantic_cache_used": false,
            "session_id": fixture.bundle.id.uuidString,
            "bundle_manifest_sha256": sha256(try Data(contentsOf: fixture.bundle.manifestURL)),
            "output_mode": "CHAPTER_DAY",
            "timeline_date": fixture.bundle.day.rawValue,
            "observations": observations,
            "moments": [moment],
            "chapters": [chapter],
            "ahas": [],
            "decision_trace": decisionTrace,
            "trace": [
                "run_id": runID,
                "pipeline_version": X02StagedPipelineClient.pipelineVersion,
                "execution_mode": X02StagedPipelineClient.resultExecutionMode,
                "evaluation_run_mode": X02StagedPipelineClient.evaluationRunMode,
                "cross_run_semantic_cache_used": false,
                "input_bundle_version": X02StagedPipelineClient.appLibraryBundleVersion,
                "evidence_profile_version": X02StagedPipelineClient.phoneTestEvidenceProfileVersion,
                "provider": "alibaba_model_studio",
                "model": "qwen3-vl-flash-2026-01-22",
                "request_id": requestID,
                "request_ids": [requestID],
                "model_calls": 1,
                "asset_count": assetIDs.count,
                "evidence_frame_count": middleFrameIDs.count,
                "model_frame_count": middleFrameIDs.count,
                "uploaded_bytes": uploadedBytes,
                "model_evidence_bytes": modelEvidenceBytes,
                "originals_uploaded": 0,
                "input_tokens": 100,
                "output_tokens": 50,
                "latency_seconds": 0.25,
                "estimated_cost_usd": 0.001,
                "stage_metrics": stageMetrics,
                "total_duration_ms": 18.0,
                "stage_metric_scope": "Contract-test measured staged-preview work.",
                "s13_status": "NOT_EXECUTED_IN_WEB_PREVIEW"
            ]
        ]
    }

    private func x02RejectionPayloads(for fixture: X02AdmissionFixture) throws -> [(String, Data)] {
        let base = try x02Payload(for: fixture)
        var cases: [(String, Data)] = []

        var productionReady = base
        productionReady["production_ready"] = true
        cases.append(("Production-ready flag escalation", try jsonData(productionReady)))

        var historicalSchema = base
        historicalSchema["schema_version"] = X02StagedPipelineClient.historicalX02V02SchemaVersion
        cases.append(("Historical V02 live-result handshake", try jsonData(historicalSchema)))

        var wrongSemanticContract = base
        wrongSemanticContract["observation_semantic_contract_sha256"] = String(repeating: "0", count: 64)
        cases.append(("Observation semantic-contract mismatch", try jsonData(wrongSemanticContract)))

        var wrongDegradationContract = base
        wrongDegradationContract["field_degradation_contract_sha256"] = String(repeating: "0", count: 64)
        cases.append(("Field-degradation contract mismatch", try jsonData(wrongDegradationContract)))

        var cachedRun = base
        cachedRun["cross_run_semantic_cache_used"] = true
        cases.append(("Cross-run semantic cache escalation", try jsonData(cachedRun)))

        var wrongBundle = base
        wrongBundle["bundle_manifest_sha256"] = String(repeating: "0", count: 64)
        cases.append(("immutable bundle mismatch", try jsonData(wrongBundle)))

        var missingObservation = base
        var observations = missingObservation["observations"] as! [[String: Any]]
        observations.removeLast()
        missingObservation["observations"] = observations
        cases.append(("missing Asset Observation", try jsonData(missingObservation)))

        var wrongExposure = base
        var decisionTrace = wrongExposure["decision_trace"] as! [String: Any]
        var evidence = decisionTrace["evidence_selection"] as! [String: Any]
        var selected = evidence["selected"] as! [[String: Any]]
        selected[0]["window_index"] = 5
        evidence["selected"] = selected
        decisionTrace["evidence_selection"] = evidence
        wrongExposure["decision_trace"] = decisionTrace
        cases.append(("changed per-Asset Frame exposure", try jsonData(wrongExposure)))

        var wrongInputBundle = base
        var wrongInputTrace = wrongInputBundle["trace"] as! [String: Any]
        wrongInputTrace["input_bundle_version"] = AppLibraryBundleManifest.historicalVersionV01
        wrongInputBundle["trace"] = wrongInputTrace
        cases.append(("Historical input bundle for a V03 App run", try jsonData(wrongInputBundle)))

        var wrongEvidenceProfile = base
        var wrongProfileTrace = wrongEvidenceProfile["trace"] as! [String: Any]
        wrongProfileTrace["evidence_profile_version"] = "FIXED_THREE_FRAME_V01"
        wrongEvidenceProfile["trace"] = wrongProfileTrace
        cases.append(("Wrong Evidence profile", try jsonData(wrongEvidenceProfile)))

        var invalidDegradation = base
        var degradedObservations = invalidDegradation["observations"] as! [[String: Any]]
        var firstDegradations = degradedObservations[0]["degraded_fields"] as! [[String: Any]]
        firstDegradations[0]["original_value_sentinel"] = "raw private value"
        degradedObservations[0]["degraded_fields"] = firstDegradations
        invalidDegradation["observations"] = degradedObservations
        cases.append(("Unredacted field-degradation value", try jsonData(invalidDegradation)))

        var wrongSelectedMedia = base
        var chapters = wrongSelectedMedia["chapters"] as! [[String: Any]]
        var media = chapters[0]["selected_media"] as! [[String: Any]]
        media[0]["observation_id"] = UUID().uuidString
        chapters[0]["selected_media"] = media
        wrongSelectedMedia["chapters"] = chapters
        cases.append(("broken selected-media lineage", try jsonData(wrongSelectedMedia)))

        var executedS13 = base
        var executedDecision = executedS13["decision_trace"] as! [String: Any]
        var statuses = executedDecision["stage_statuses"] as! [[String: Any]]
        let s13Index = statuses.firstIndex { $0["stage"] as? String == "S13_HQ_EXPORT" }!
        statuses[s13Index]["status"] = "COMPLETED"
        executedDecision["stage_statuses"] = statuses
        executedS13["decision_trace"] = executedDecision
        cases.append(("S13 execution claim", try jsonData(executedS13)))

        var fixtureProvider = base
        var fixtureTrace = fixtureProvider["trace"] as! [String: Any]
        fixtureTrace["provider"] = "fixture"
        fixtureProvider["trace"] = fixtureTrace
        cases.append(("fixture provider", try jsonData(fixtureProvider)))

        var originalsUploaded = base
        var uploadTrace = originalsUploaded["trace"] as! [String: Any]
        uploadTrace["originals_uploaded"] = 1
        originalsUploaded["trace"] = uploadTrace
        cases.append(("original media upload", try jsonData(originalsUploaded)))

        var wrongCounts = base
        var countDecision = wrongCounts["decision_trace"] as! [String: Any]
        var counts = countDecision["counts"] as! [String: Any]
        counts["published_preview_chapter_count"] = 2
        countDecision["counts"] = counts
        wrongCounts["decision_trace"] = countDecision
        cases.append(("decision count mismatch", try jsonData(wrongCounts)))

        return cases
    }

    private struct X01AdmissionFixture {
        let root: URL
        let bundle: AppLibraryEvidenceBundle
        let assets: [RawAsset]
    }

    private func x01AdmissionFixture() async throws -> X01AdmissionFixture {
        let root = temporaryDirectory("x01-admission")
        let rawStore = FileRawAssetStore(rootURL: root.appendingPathComponent("raw"))
        let workspace = try await rawStore.beginImport()
        let filename = "x01-source.jpg"
        let sourceData = try await syntheticJPEG()
        try sourceData.write(to: workspace.directory.appendingPathComponent(filename))
        let capturedAt = ISO8601DateFormatter().date(from: "2026-08-31T08:30:00Z")!
        let day = LocalDay(rawValue: "2026-08-31")
        let prepared = PreparedRawAsset(
            id: UUID(),
            source: .photoLibraryTest,
            kind: .photo,
            importedAt: capturedAt,
            capturedAt: capturedAt,
            captureTimeTrust: .embeddedMetadata,
            captureTimeZoneIdentifier: "UTC",
            captureUTCOffsetMinutes: 0,
            localDay: day,
            durationSeconds: nil,
            pixelWidth: 1_200,
            pixelHeight: 900,
            fileSizeBytes: Int64(sourceData.count),
            contentSHA256: sha256(sourceData),
            selectionOrder: 0,
            stagedFilename: filename
        )
        let receipt = try await rawStore.commitImport([prepared], from: workspace)
        let builder = AppLibraryEvidenceBuilder(
            archiveRoot: root.appendingPathComponent("evidence"),
            rawAssetStore: rawStore
        )
        let bundle = try await builder.build(day: day, assets: receipt.importedAssets)
        return X01AdmissionFixture(root: root, bundle: bundle, assets: receipt.importedAssets)
    }

    private func x01Health() -> X01HealthStatus {
        X01HealthStatus(
            provider: "alibaba_model_studio",
            model: "qwen3-vl-flash-2026-01-22",
            maximumAssets: 24,
            modelReady: true
        )
    }

    private func x01Payload(for fixture: X01AdmissionFixture) throws -> [String: Any] {
        let asset = fixture.assets[0]
        let manifestAsset = fixture.bundle.manifest.assets[0]
        let frameIDs = manifestAsset.frames.map(\.frameID)
        let momentID = UUID().uuidString
        let chapterID = UUID().uuidString
        let uploadedBytes = manifestAsset.frames.reduce(0) { $0 + Int($1.byteCount) }
        return [
            "schema_version": X01ResearchPipelineClient.schemaVersion,
            "experiment": X01ResearchPipelineClient.experiment,
            "experimental": true,
            "leaderboard_eligible": false,
            "session_id": fixture.bundle.id.uuidString,
            "bundle_manifest_sha256": sha256(try Data(contentsOf: fixture.bundle.manifestURL)),
            "output_mode": "CHAPTER_DAY",
            "timeline_date": ISO8601DateFormatter().string(from: asset.capturedAt),
            "observations": [[
                "id": "observation-1",
                "asset_id": asset.id.uuidString,
                "evidence_frame_ids": frameIDs,
                "observed_facts": ["A grounded non-personal test scene is visible."],
                "uncertainty": "",
                "confidence": 0.95
            ]],
            "moments": [[
                "id": momentID,
                "asset_id": asset.id.uuidString,
                "time_label": "Morning",
                "caption": "A grounded research moment",
                "confidence": 0.92,
                "evidence_frame_ids": frameIDs
            ]],
            "chapters": [[
                "id": chapterID,
                "title": "A Test Morning",
                "time_label": "Morning",
                "story": "A grounded chapter generated from the submitted test scene.",
                "tags": ["Test"],
                "moment_ids": [momentID],
                "hero_asset_id": asset.id.uuidString,
                "confidence": 0.91,
                "evidence_frame_ids": frameIDs,
                "claims": [[
                    "text": "The submitted test scene is visible.",
                    "claim_type": "OBSERVED",
                    "evidence_frame_ids": [frameIDs[0]]
                ]]
            ]],
            "ahas": [],
            "trace": [
                "pipeline_version": X01ResearchPipelineClient.pipelineVersion,
                "provider": "alibaba_model_studio",
                "model": "qwen3-vl-flash-2026-01-22",
                "request_id": "qwen-request-contract-test",
                "model_calls": 1,
                "asset_count": 1,
                "evidence_frame_count": frameIDs.count,
                "model_frame_count": 1,
                "uploaded_bytes": uploadedBytes,
                "originals_uploaded": 0,
                "input_tokens": 120,
                "output_tokens": 80,
                "latency_seconds": 1.25,
                "estimated_cost_usd": 0.001,
                "pricing": [
                    "currency": "CNY",
                    "input_rate_per_million": 1.0,
                    "output_rate_per_million": 3.0,
                    "native_currency_per_usd": 7.0,
                    "estimated_cost_native": 0.007,
                    "basis": "contract-test"
                ]
            ]
        ]
    }

    private func x01RejectionPayloads(for fixture: X01AdmissionFixture) throws -> [(String, Data)] {
        let base = try x01Payload(for: fixture)
        var cases: [(String, Data)] = []

        var wrongExperiment = base
        wrongExperiment["experiment"] = "WRONG_EXPERIMENT"
        cases.append(("wrong experiment", try jsonData(wrongExperiment)))

        var wrongTimeline = base
        wrongTimeline["timeline_date"] = "2026-09-01T08:30:00Z"
        cases.append(("wrong local day", try jsonData(wrongTimeline)))

        var wrongObservation = base
        var observations = wrongObservation["observations"] as! [[String: Any]]
        observations[0]["evidence_frame_ids"] = ["unknown-frame"]
        wrongObservation["observations"] = observations
        cases.append(("cross-asset Observation Evidence", try jsonData(wrongObservation)))

        var wrongClaim = base
        var chapters = wrongClaim["chapters"] as! [[String: Any]]
        var claims = chapters[0]["claims"] as! [[String: Any]]
        claims[0]["evidence_frame_ids"] = ["unknown-frame"]
        chapters[0]["claims"] = claims
        wrongClaim["chapters"] = chapters
        cases.append(("unknown claim Evidence", try jsonData(wrongClaim)))

        var fixtureProvider = base
        var fixtureTrace = fixtureProvider["trace"] as! [String: Any]
        fixtureTrace["provider"] = "fixture"
        fixtureTrace["model"] = "fixture-contract-only-v1"
        fixtureTrace["model_calls"] = 0
        fixtureProvider["trace"] = fixtureTrace
        cases.append(("fixture provider", try jsonData(fixtureProvider)))

        var uploadedOriginal = base
        var originalTrace = uploadedOriginal["trace"] as! [String: Any]
        originalTrace["originals_uploaded"] = 1
        uploadedOriginal["trace"] = originalTrace
        cases.append(("original media upload", try jsonData(uploadedOriginal)))

        var wrongAssetCount = base
        var countTrace = wrongAssetCount["trace"] as! [String: Any]
        countTrace["asset_count"] = 2
        wrongAssetCount["trace"] = countTrace
        cases.append(("trace asset count mismatch", try jsonData(wrongAssetCount)))

        var highlightWithTwoAhas = base
        var ahaCandidates = highlightWithTwoAhas["chapters"] as! [[String: Any]]
        var secondAha = ahaCandidates[0]
        secondAha["id"] = UUID().uuidString
        ahaCandidates.append(secondAha)
        highlightWithTwoAhas["chapters"] = []
        highlightWithTwoAhas["ahas"] = ahaCandidates
        highlightWithTwoAhas["output_mode"] = "HIGHLIGHT_DAY"
        cases.append(("Highlight Day with two Ahas", try jsonData(highlightWithTwoAhas)))

        return cases
    }

    private func jsonData(_ object: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    private func preparedAsset(filename: String, digest: String, order: Int) -> PreparedRawAsset {
        let date = Date(timeIntervalSince1970: 1_700_000_000 + Double(order))
        return PreparedRawAsset(
            id: UUID(),
            source: .photoLibraryTest,
            kind: .photo,
            importedAt: date,
            capturedAt: date,
            captureTimeTrust: .importFallback,
            captureTimeZoneIdentifier: "UTC",
            captureUTCOffsetMinutes: 0,
            localDay: LocalDay(date: date, timeZone: TimeZone(secondsFromGMT: 0)!),
            durationSeconds: nil,
            pixelWidth: 1,
            pixelHeight: 1,
            fileSizeBytes: 17,
            contentSHA256: digest,
            selectionOrder: order,
            stagedFilename: filename
        )
    }

    private func temporaryDirectory(_ name: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("DiaryOneTests-\(name)-\(UUID().uuidString)", isDirectory: true)
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    @MainActor
    private func syntheticJPEG(seed: Int = 0) throws -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1_200, height: 900))
        let image = renderer.image { context in
            let shift = CGFloat(seed % 5) * 0.08
            UIColor(red: 0.55 + shift, green: 0.42, blue: 0.24, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1_200, height: 900))
            UIColor.white.setFill()
            context.fill(CGRect(x: 180, y: 160, width: 620, height: 410))
        }
        guard let data = image.jpegData(compressionQuality: 0.9) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return data
    }

    private func syntheticVideo(at url: URL, durationSeconds: Int) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: 320,
                AVVideoHeightKey: 240
            ]
        )
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                kCVPixelBufferWidthKey as String: 320,
                kCVPixelBufferHeightKey as String: 240
            ]
        )
        guard writer.canAdd(input) else { throw CocoaError(.featureUnsupported) }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)

        for second in 0...durationSeconds {
            while !input.isReadyForMoreMediaData {
                try Task.checkCancellation()
                await Task.yield()
            }
            guard let pool = adaptor.pixelBufferPool else { throw CocoaError(.fileWriteUnknown) }
            var buffer: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                  let buffer else {
                throw CocoaError(.fileWriteUnknown)
            }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer) {
                memset(base, Int32((second * 17) % 255), CVPixelBufferGetDataSize(buffer))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(second), timescale: 1)) else {
                throw writer.error ?? CocoaError(.fileWriteUnknown)
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw writer.error ?? CocoaError(.fileWriteUnknown)
        }
    }
}

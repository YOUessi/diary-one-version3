import XCTest
@testable import DiaryOneInternal

final class V4QueueAlignmentTests: XCTestCase {
    private func asset(kind: RawMediaKind = .photo, duration: Double? = nil,
                       bytes: Int64 = 1, day: String = "2026-11-01") -> RawAsset {
        RawAsset(id: UUID(), source: .photoLibraryTest, kind: kind, importedAt: Date(), capturedAt: Date(),
            captureTimeTrust: .importFallback, captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
            localDay: LocalDay(rawValue: day), durationSeconds: duration,
            pixelWidth: 768, pixelHeight: 1024, fileSizeBytes: bytes,
            contentSHA256: String(repeating: "a", count: 64), selectionOrder: 0, relativeMediaPath: "photo.jpg")
    }

    func testCapacityRejectsBeforeModelOrMediaAccess() throws {
        XCTAssertNoThrow(try V4UploadCapacity.validate((0..<240).map { _ in asset() }))
        XCTAssertThrowsError(try V4UploadCapacity.validate((0..<241).map { _ in asset() }))
        XCTAssertThrowsError(try V4UploadCapacity.validate([]))
        XCTAssertThrowsError(try V4UploadCapacity.validate([asset(bytes: 0)]))
        XCTAssertThrowsError(try V4UploadCapacity.validate([asset(bytes: 512 * 1_024 * 1_024 + 1)]))
        XCTAssertNoThrow(try V4UploadCapacity.validate((0..<170).map { _ in asset(kind: .video, duration: 5) }))
        XCTAssertThrowsError(try V4UploadCapacity.validate((0..<171).map { _ in asset(kind: .video, duration: 5) }))
        XCTAssertNoThrow(try V4UploadCapacity.validate((0..<42).map { _ in asset(kind: .video, duration: 120) }))
        XCTAssertThrowsError(try V4UploadCapacity.validate((0..<43).map { _ in asset(kind: .video, duration: 120) }))
        let videos = (0..<42).map { _ in asset(kind: .video, duration: 120) }
        XCTAssertNoThrow(try V4UploadCapacity.validate(videos + (0..<8).map { _ in asset() }))
        XCTAssertThrowsError(try V4UploadCapacity.validate(videos + (0..<9).map { _ in asset() }))
    }

    func testRetryAfterHandlesSecondsDateAndMalformedValues() {
        let now = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(V4RetryAfter.delay("3", now: now), 3)
        XCTAssertEqual(V4RetryAfter.delay("0", now: now), 1)
        XCTAssertEqual(V4RetryAfter.delay("999999", now: now), 86400)
        XCTAssertEqual(V4RetryAfter.delay("Thu, 01 Jan 1970 00:01:30 GMT", now: now), 90)
        XCTAssertEqual(V4RetryAfter.delay("Thu, 01 Jan 1970 00:00:00 GMT", now: now), 1)
        let invalidHeaders: [String?] = [nil, "invalid", "NaN", "-5"]
        for invalid in invalidHeaders {
            XCTAssertEqual(V4RetryAfter.delay(invalid, now: now), 60)
        }
    }

    func testLocalIntentDrivesExistingPreparingPageBeforeServerJobExists() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let intents = root.appendingPathComponent("ImportIntents")
        try FileManager.default.createDirectory(at: intents, withIntermediateDirectories: true)
        let scope = UUID().uuidString, day = "2026-11-01"
        let file = intents.appendingPathComponent(day + ".json")
        try JSONSerialization.data(withJSONObject: ["scope": scope, "revisionID": UUID().uuidString]).write(to: file)
        let repository = V4ChapterRepository(root: root.appendingPathComponent("Revisions"),
            scope: scope, preparationRoot: intents)
        let model = try await repository.day(id: day)
        XCTAssertEqual(model?.presentationState, .preparing)
        let overview = try await repository.overview()
        XCTAssertEqual(overview.calendarActivities[day], .preparing)
        let history = try await repository.history(before: nil, limit: 10)
        XCTAssertEqual(history.days.first?.id, day)
        try FileManager.default.moveItem(at: file, to: intents.appendingPathComponent(day + ".blocked"))
        let blocked = try await repository.day(id: day)
        XCTAssertEqual(blocked?.presentationState, .emptyPastDay)
        let after = try await repository.overview()
        XCTAssertNil(after.calendarActivities[day])
    }

    @MainActor func testOversizedDateIsPausedDurablyAndRetryDoesNotLoseInput() async throws {
        let scope = UUID().uuidString
        let base = DiaryOneStorageLocation.baseURL(storageNamespace: "DiaryOneNative-" + scope)
        defer { try? FileManager.default.removeItem(at: base) }
        let client = try V4BFFClient(baseURL: URL(string: "https://bff.diary.luxe")!,
            vault: .init(account: "test-" + scope))
        let user = V4NativeUser(scope: scope, client: client)
        try await user.persistIntent((0..<241).map { _ in asset() })
        XCTAssertTrue(user.hasIntents)
        let notice = try await user.prepareNextIntent()
        XCTAssertNotNil(notice)
        XCTAssertFalse(user.hasIntents)
        XCTAssertFalse(user.hasPrepared)
        XCTAssertNotNil(try user.blockedNotice())
        let restored = V4NativeUser(scope: scope, client: client)
        XCTAssertTrue(try restored.retryBlockedIntent())
        XCTAssertTrue(restored.hasIntents)
        let intentFile = base.appendingPathComponent("ImportIntents/2026-11-01.json")
        let content = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: intentFile)) as? [String: Any])
        XCTAssertEqual((content["assets"] as? [[String: Any]])?.count, 241)
        let beforeRetry = try Data(contentsOf: intentFile)
        let oldFailure = V4SavedRevision(scope: scope, day: "2026-11-01", revisionID: UUID().uuidString,
            jobID: UUID().uuidString, sessionID: UUID().uuidString, manifestSHA256: String(repeating: "b", count: 64),
            createdAt: Date(timeIntervalSince1970: 0), assets: [asset()], mediaURLs: [:], frameTimesMS: [:],
            result: nil, status: "failed")
        try await restored.retryFailedRevision(oldFailure)
        XCTAssertEqual(try Data(contentsOf: intentFile), beforeRetry)
    }

    @MainActor func testSubmissionBackoffSurvivesRestartWithoutNetwork() throws {
        let scope = UUID().uuidString
        let base = DiaryOneStorageLocation.baseURL(storageNamespace: "DiaryOneNative-" + scope)
        defer { try? FileManager.default.removeItem(at: base) }
        let client = try V4BFFClient(baseURL: URL(string: "https://bff.diary.luxe")!,
            vault: .init(account: "test-" + scope))
        let user = V4NativeUser(scope: scope, client: client)
        XCTAssertTrue(user.canSubmit)
        try user.deferSubmission(seconds: 300)
        let restored = V4NativeUser(scope: scope, client: client)
        XCTAssertFalse(restored.canSubmit)
        XCTAssertEqual(restored.submissionWait, 60)
    }

    @MainActor func testMissingLocalAssetPausesOnlyItsDateAndRetainsRetryInput() async throws {
        let scope = UUID().uuidString
        let base = DiaryOneStorageLocation.baseURL(storageNamespace: "DiaryOneNative-" + scope)
        defer { try? FileManager.default.removeItem(at: base) }
        let client = try V4BFFClient(baseURL: URL(string: "https://bff.diary.luxe")!,
            vault: .init(account: "test-" + scope))
        let user = V4NativeUser(scope: scope, client: client)
        // The first input refers to a missing ledger asset. This fails before
        // image decoding or inference, and must not stop another date's queue.
        try await user.persistIntent([asset(day: "2026-11-01")])
        try await user.persistIntent((0..<241).map { _ in asset(day: "2026-11-02") })
        let firstNotice = try await user.prepareNextIntent()
        XCTAssertTrue(firstNotice?.contains("2026-11-01") == true)
        XCTAssertTrue(user.hasIntents)
        let blocked = base.appendingPathComponent("ImportIntents/2026-11-01.blocked")
        let value = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: blocked)) as? [String: Any])
        XCTAssertEqual(value["blockedReason"] as? String, "INVALID_LOCAL_MEDIA")
        XCTAssertEqual((value["assets"] as? [[String: Any]])?.count, 1)
        let nextNotice = try await user.prepareNextIntent()
        XCTAssertTrue(nextNotice?.contains("2026-11-02") == true)
        XCTAssertFalse(user.hasIntents)
        let restored = V4NativeUser(scope: scope, client: client)
        XCTAssertTrue(try restored.retryBlockedIntent())
        XCTAssertTrue(restored.hasIntents)
        XCTAssertTrue(FileManager.default.fileExists(atPath:
            base.appendingPathComponent("ImportIntents/2026-11-01.json").path))
    }

    @MainActor func testLeftoverPreparedFileNeverResetsRecordedJobOrDeletesNewerInput() async throws {
        for status in ["pending", "processing", "succeeded", "failed"] {
            let scope = UUID().uuidString
            let base = DiaryOneStorageLocation.baseURL(storageNamespace: "DiaryOneNative-" + scope)
            defer { try? FileManager.default.removeItem(at: base) }
            let client = try V4BFFClient(baseURL: URL(string: "https://bff.diary.luxe")!,
                vault: .init(account: "test-" + scope))
            let user = V4NativeUser(scope: scope, client: client)
            let revision = UUID().uuidString, session = UUID().uuidString, hash = String(repeating: "a", count: 64)
            let prepared = V4PreparedUpload(revisionID: revision, sessionID: session, manifestSHA256: hash,
                createdAt: Date(), day: "2026-11-01", scope: scope, assets: [asset()], mediaURLs: [:],
                frameTimesMS: [:], parts: [])
            try await user.persist(prepared)
            try await user.repository.save(.init(scope: scope, day: prepared.day, revisionID: revision,
                jobID: UUID().uuidString, sessionID: session, manifestSHA256: hash, createdAt: prepared.createdAt,
                assets: prepared.assets, mediaURLs: [:], frameTimesMS: [:], result: nil, status: status))
            let recordedFile = base.appendingPathComponent("CloudRevisions/" + revision + ".json")
            let recordedBytes = try Data(contentsOf: recordedFile)
            try await user.persistIntent([asset()]) // A later import owns the same date.
            let intentFile = base.appendingPathComponent("ImportIntents/2026-11-01.json")
            let newerInput = try Data(contentsOf: intentFile)
            try await user.dispatchPrepared() // Must finish without credentials or a network request.
            XCTAssertFalse(user.hasPrepared)
            XCTAssertEqual(try Data(contentsOf: recordedFile), recordedBytes)
            XCTAssertEqual(try Data(contentsOf: intentFile), newerInput)
        }
    }

    @MainActor func testConflictingPreparedReceiptIsNotDeletedOrDispatched() async throws {
        let scope = UUID().uuidString
        let base = DiaryOneStorageLocation.baseURL(storageNamespace: "DiaryOneNative-" + scope)
        defer { try? FileManager.default.removeItem(at: base) }
        let client = try V4BFFClient(baseURL: URL(string: "https://bff.diary.luxe")!,
            vault: .init(account: "test-" + scope))
        let user = V4NativeUser(scope: scope, client: client)
        let revision = UUID().uuidString, hash = String(repeating: "a", count: 64)
        let prepared = V4PreparedUpload(revisionID: revision, sessionID: UUID().uuidString, manifestSHA256: hash,
            createdAt: Date(), day: "2026-11-01", scope: scope, assets: [asset()], mediaURLs: [:], frameTimesMS: [:], parts: [])
        try await user.persist(prepared)
        try await user.repository.save(.init(scope: scope, day: prepared.day, revisionID: revision,
            jobID: UUID().uuidString, sessionID: UUID().uuidString, manifestSHA256: hash, createdAt: prepared.createdAt,
            assets: prepared.assets, mediaURLs: [:], frameTimesMS: [:], result: nil, status: "succeeded"))
        do { try await user.dispatchPrepared(); XCTFail("Conflicting local receipts must stop") }
        catch V4IntegrationError.invalidResponse {}
        XCTAssertTrue(user.hasPrepared)
        let recorded = try await user.repository.revisions()
        XCTAssertEqual(recorded.first?.status, "succeeded")
    }

    @MainActor func testExplicitFailedJobRetryUsesNewRevisionAndSessionIDs() async throws {
        let scope = UUID().uuidString
        let base = DiaryOneStorageLocation.baseURL(storageNamespace: "DiaryOneNative-" + scope)
        defer { try? FileManager.default.removeItem(at: base) }
        let client = try V4BFFClient(baseURL: URL(string: "https://bff.diary.luxe")!,
            vault: .init(account: "test-" + scope))
        let user = V4NativeUser(scope: scope, client: client)
        let failed = V4SavedRevision(scope: scope, day: "2026-11-01", revisionID: UUID().uuidString,
            jobID: UUID().uuidString, sessionID: UUID().uuidString, manifestSHA256: String(repeating: "b", count: 64),
            createdAt: Date(), assets: [asset()], mediaURLs: [:], frameTimesMS: [:], result: nil, status: "failed")
        try await user.repository.save(failed)
        try await user.retryFailedRevision(failed)
        let file = base.appendingPathComponent("ImportIntents/2026-11-01.json")
        let input = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertNotEqual(input["revisionID"] as? String, failed.revisionID)
        XCTAssertNotEqual(input["sessionID"] as? String, failed.sessionID)
        XCTAssertEqual((input["assets"] as? [[String: Any]])?.count, failed.assets.count)
    }
}

import Foundation
import Testing
@testable import DiaryOneInternal

struct Build2DiaryContractTests {
    @Test func todayFactsResolveToAllSevenAcceptedFigmaStates() {
        let first = UUID()
        let second = UUID()
        let cases: [(DiaryDayPresentationState, Bool, Int, Set<UUID>, Set<UUID>, Bool)] = [
            (.ready, true, 1, [first], [first], false),
            (.unsynced, false, 0, [first], [], false),
            (.preparing, false, 0, [first], [], true),
            (.readyWithNewRecordings, true, 1, [first, second], [first], false),
            (.readyWhilePreparing, true, 1, [first, second], [first], true),
            (.zeroCurated, true, 0, [first], [first], false),
            (.noRecordings, false, 0, [], [], false)
        ]

        for item in cases {
            let actual = DiaryTodayStateResolver.resolve(
                hasAcceptedResult: item.1,
                curatedItemCount: item.2,
                rawAssetIDs: item.3,
                coveredAssetIDs: item.4,
                isPreparing: item.5
            )
            #expect(actual == item.0)
        }
    }

    @Test func archiveHistoryReturnsExactlyTwoEarlierResultDaysPerPage() async throws {
        let root = temporaryDirectory("build2-history")
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = FileDiaryArchive(rootURL: root.appendingPathComponent("archive"))
        let rawStore = FileRawAssetStore(rootURL: root.appendingPathComponent("raw"))
        let acceptedAt = ISO8601DateFormatter().date(from: "2026-09-02T08:00:00Z")!
        for (index, id) in ["2026-09-01", "2026-08-31", "2026-08-30", "2026-08-29", "2026-08-28"].enumerated() {
            let result = result(dayID: id, acceptedAt: acceptedAt.addingTimeInterval(Double(index)))
            let run = DiaryPipelineRun(
                id: UUID(),
                day: result.day,
                mode: .localInteractionPreview,
                startedAt: acceptedAt,
                updatedAt: acceptedAt,
                phase: .ready,
                evidenceBundleID: nil,
                remoteJobID: nil,
                resultID: result.id,
                errorMessage: nil
            )
            try await archive.appendResult(result, completing: run)
        }
        let repository = ArchiveDiaryRepository(
            rawAssetStore: rawStore,
            diaryArchive: archive,
            fixedNow: ISO8601DateFormatter().date(from: "2026-09-02T12:00:00Z")!,
            timeZone: TimeZone(secondsFromGMT: 0)!
        )

        let first = try await repository.history(before: nil, limit: 2)
        #expect(first.days.map(\.id) == ["2026-09-01", "2026-08-31"])
        #expect(first.nextCursor == "2026-08-31")

        let second = try await repository.history(before: first.nextCursor, limit: 2)
        #expect(second.days.map(\.id) == ["2026-08-30", "2026-08-29"])
        #expect(second.nextCursor == "2026-08-29")
    }

    @MainActor
    @Test func failedNextHistoryPagePreservesTheTwoAlreadyLoadedDays() async {
        let repository = FailingSecondPageRepository()
        let store = DiaryPresentationStore(repository: repository)

        await store.start()
        #expect(store.historyDays.map(\.id) == ["2026-09-01", "2026-08-31"])
        #expect(store.historyLoadState == .idle)

        await store.loadNextHistoryPage()
        #expect(store.historyLoadState == .failed)
        #expect(store.historyDays.map(\.id) == ["2026-09-01", "2026-08-31"])
    }

    @MainActor
    @Test func equalTimestampResultsUseTheLatestAppendAfterArchiveReload() async throws {
        let root = temporaryDirectory("build2-result-tie")
        defer { try? FileManager.default.removeItem(at: root) }
        let rawStore = FileRawAssetStore(rootURL: root.appendingPathComponent("raw"))
        let archive = FileDiaryArchive(rootURL: root.appendingPathComponent("archive"))
        let acceptedAt = ISO8601DateFormatter().date(from: "2026-09-02T08:00:00Z")!
        let dayID = "2026-08-31"
        for revision in ["first", "second"] {
            let result = result(dayID: dayID, acceptedAt: acceptedAt, revision: revision)
            try await archive.appendResult(result, completing: DiaryPipelineRun(
                id: UUID(), day: result.day, mode: .localInteractionPreview,
                startedAt: acceptedAt, updatedAt: acceptedAt, phase: .ready,
                evidenceBundleID: nil, remoteJobID: nil, resultID: result.id,
                errorMessage: nil
            ))
        }
        let reloadedArchive = FileDiaryArchive(rootURL: root.appendingPathComponent("archive"))
        let repository = ArchiveDiaryRepository(
            rawAssetStore: rawStore, diaryArchive: reloadedArchive,
            fixedNow: acceptedAt, timeZone: TimeZone(secondsFromGMT: 0)!
        )
        let projected = try #require(try await repository.day(id: dayID))
        #expect(projected.items.first?.id == "small-memory-result-2026-08-31-second:aha-2026-08-31")

        let suite = "com.nexleap.diaryone.tests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let model = DiaryOneAppModel(
            rawAssetStore: rawStore, diaryArchive: reloadedArchive,
            evidenceBuilder: AppLibraryEvidenceBuilder(
                archiveRoot: root.appendingPathComponent("evidence"), rawAssetStore: rawStore
            ),
            preferences: preferences
        )
        await model.start()
        #expect(model.latestResult(for: LocalDay(rawValue: dayID))?.id == "result-2026-08-31-second")
        #expect(model.latestResult?.id == "result-2026-08-31-second")
        #expect(try await reloadedArchive.snapshot().results.count == 2)
    }

    private func result(dayID: String, acceptedAt: Date, revision: String = "initial") -> DiaryDayResult {
        let day = LocalDay(rawValue: dayID)
        return DiaryDayResult(
            id: "result-\(dayID)-\(revision)",
            day: day,
            revisionID: "revision-\(dayID)-\(revision)",
            pipelineVersion: "test",
            state: .highlightDay,
            moments: [],
            chapters: [],
            ahas: [
                DiaryAha(
                    id: "aha-\(dayID)",
                    momentLine: "Memory for \(dayID)",
                    timeLabel: "Morning",
                    tagIDs: [],
                    heroMomentID: "missing"
                )
            ],
            acceptedAt: acceptedAt
        )
    }

    private func temporaryDirectory(_ name: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("DiaryOneTests-\(name)-\(UUID().uuidString)", isDirectory: true)
    }
}

private actor FailingSecondPageRepository: DiaryRepository {
    func overview() async throws -> DiaryOverviewVM {
        DiaryOverviewVM(
            todayID: "2026-09-02",
            today: day("2026-09-02", heading: "Today"),
            calendarActivities: [:]
        )
    }

    func history(before cursor: String?, limit: Int) async throws -> DiaryHistoryPageVM {
        if cursor != nil { throw TestFailure() }
        return DiaryHistoryPageVM(
            days: [
                day("2026-09-01", heading: "Yesterday"),
                day("2026-08-31", heading: "Monday")
            ],
            nextCursor: "2026-08-31"
        )
    }

    func day(id: String) async throws -> DiaryDayVM? { nil }

    private func day(_ id: String, heading: String) -> DiaryDayVM {
        DiaryDayVM(
            id: id,
            heading: heading,
            dateLabel: id,
            canShare: false,
            items: [.smallMemory(SmallMemoryVM(id: "memory-\(id)", text: id))]
        )
    }

    private struct TestFailure: LocalizedError {
        var errorDescription: String? { "Expected pagination failure" }
    }
}

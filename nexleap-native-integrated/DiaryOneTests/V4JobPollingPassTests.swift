import Foundation
import XCTest
@testable import DiaryOneInternal

@MainActor final class V4JobPollingPassTests: XCTestCase {
    private func saved() -> V4SavedRevision {
        .init(scope: UUID().uuidString, day: "2026-11-09", revisionID: UUID().uuidString,
            jobID: UUID().uuidString, sessionID: UUID().uuidString, manifestSHA256: String(repeating: "a", count: 64),
            createdAt: Date(), assets: [], mediaURLs: [:], frameTimesMS: [:], result: nil, status: "pending")
    }
    func testMalformedFirstJobDoesNotHideFollowingSuccessfulJob() async throws {
        let bad = saved(), good = saved()
        var queried: [String] = [], blocked: [String] = [], published: [String] = []
        try await V4JobPollingPass.run([bad, good], excluding: [], isCurrent: { true }, poll: { item in
            queried.append(item.jobID)
            if item.jobID == bad.jobID { throw V4IntegrationError.invalidResponse }
            return .init(status: "succeeded", missingRemoteJob: false)
        }, onResult: { item, result in
            XCTAssertEqual(result.status, "succeeded"); published.append(item.jobID)
        }, onProtocolFailure: { blocked.append($0.jobID) })
        XCTAssertEqual(queried, [bad.jobID, good.jobID])
        XCTAssertEqual(blocked, [bad.jobID]); XCTAssertEqual(published, [good.jobID])
    }
    func testBlockedJobIsSkippedWhileOtherJobsContinue() async throws {
        let bad = saved(), good = saved()
        var queried: [String] = []
        try await V4JobPollingPass.run([bad, good], excluding: [bad.jobID], isCurrent: { true }, poll: { item in
            queried.append(item.jobID); return .init(status: "processing", missingRemoteJob: false)
        }, onResult: { _, _ in }, onProtocolFailure: { _ in XCTFail("Already blocked") })
        XCTAssertEqual(queried, [good.jobID])
    }
    func testExplicitUnblockQueriesOriginalTaskIDAgain() async throws {
        let item = saved()
        var blocked: Set<String> = [item.jobID], queried: [String] = []
        blocked.remove(item.jobID)
        try await V4JobPollingPass.run([item], excluding: blocked, isCurrent: { true }, poll: { original in
            queried.append(original.jobID)
            XCTAssertEqual(original.revisionID, item.revisionID)
            return .init(status: "succeeded", missingRemoteJob: false)
        }, onResult: { _, _ in }, onProtocolFailure: { _ in XCTFail("Valid reply") })
        XCTAssertEqual(queried, [item.jobID])
    }
    func testServiceWideErrorsAreNotQuarantinedAsIndividualJobs() async throws {
        let failures: [Error] = [V4IntegrationError.unauthorized, V4IntegrationError.rateLimited(60),
            V4IntegrationError.server(503), URLError(.notConnectedToInternet)]
        for error in failures {
            var queries = 0, isolated = 0
            do {
                try await V4JobPollingPass.run([saved(), saved()], excluding: [], isCurrent: { true }, poll: { _ in
                    queries += 1; throw error
                }, onResult: { _, _ in XCTFail("Unexpected result") }, onProtocolFailure: { _ in isolated += 1 })
                XCTFail("Service failure must propagate")
            } catch { XCTAssertEqual(queries, 1); XCTAssertEqual(isolated, 0) }
        }
    }
    func testLocalStorageFailureIsNotMistakenForResponseCorruption() async throws {
        var isolated = false
        do {
            try await V4JobPollingPass.run([saved()], excluding: [], isCurrent: { true }, poll: { _ in
                throw CocoaError(.fileWriteOutOfSpace)
            }, onResult: { _, _ in XCTFail("Storage failure") }, onProtocolFailure: { _ in isolated = true })
            XCTFail("Storage error must propagate")
        } catch { XCTAssertFalse(isolated) }
    }
    func testAccountSwitchDuringPollingCannotPublishOrQuarantineOldReply() async throws {
        for malformed in [false, true] {
            var current = true, changes = 0
            do {
                try await V4JobPollingPass.run([saved(), saved()], excluding: [], isCurrent: { current }, poll: { _ in
                    current = false
                    if malformed { throw V4IntegrationError.invalidResponse }
                    return .init(status: "succeeded", missingRemoteJob: false)
                }, onResult: { _, _ in changes += 1 }, onProtocolFailure: { _ in changes += 1 })
                XCTFail("Old account reply")
            } catch is CancellationError {}
            XCTAssertEqual(changes, 0)
        }
    }
    func testCancelledPassDoesNotBecomeAnIsolatedFailure() async throws {
        var isolated = false
        do {
            try await V4JobPollingPass.run([saved()], excluding: [], isCurrent: { true }, poll: { _ in
                throw CancellationError()
            }, onResult: { _, _ in XCTFail("Cancelled") }, onProtocolFailure: { _ in isolated = true })
            XCTFail("Cancellation must propagate")
        } catch is CancellationError {}
        XCTAssertFalse(isolated)
    }
    func testHonestFailureAndMissingJobRemainNormalTerminalOutcomes() async throws {
        var blocked = false, statuses: [String] = []
        try await V4JobPollingPass.run([saved()], excluding: [], isCurrent: { true }, poll: { _ in
            .init(status: "failed", missingRemoteJob: true)
        }, onResult: { _, result in
            XCTAssertTrue(result.missingRemoteJob); statuses.append(result.status)
        }, onProtocolFailure: { _ in blocked = true })
        XCTAssertFalse(blocked); XCTAssertEqual(statuses, ["failed"])
    }
    func testCompletedEarlierResultsRemainDeliveredWhenLaterServiceRequestFails() async throws {
        let first = saved(), second = saved()
        var delivered: [String] = []
        do {
            try await V4JobPollingPass.run([first, second], excluding: [], isCurrent: { true }, poll: { item in
                if item.jobID == second.jobID { throw URLError(.timedOut) }
                return .init(status: "succeeded", missingRemoteJob: false)
            }, onResult: { item, _ in delivered.append(item.jobID) }, onProtocolFailure: { _ in XCTFail("Timeout is not isolated") })
            XCTFail("Timeout")
        } catch let error as URLError { XCTAssertEqual(error.code, .timedOut) }
        XCTAssertEqual(delivered, [first.jobID])
    }
    func testAllBlockedWorkExitsWithoutFreeingUnknownRemoteSlots() {
        let a = saved(), b = saved(), blocked: Set<String> = [a.jobID, b.jobID]
        XCTAssertTrue(V4JobPollingPass.canFinish(active: [a, b], blocked: blocked, hasQueuedInput: true))
        XCTAssertTrue(V4JobPollingPass.canFinish(active: [a], blocked: blocked, hasQueuedInput: false))
        XCTAssertFalse(V4JobPollingPass.canFinish(active: [a], blocked: blocked, hasQueuedInput: true))
        XCTAssertFalse(V4JobPollingPass.canFinish(active: [a, b], blocked: [a.jobID], hasQueuedInput: false))
        XCTAssertFalse(V4JobPollingPass.canFinish(active: [], blocked: [], hasQueuedInput: true))
        XCTAssertTrue(V4JobPollingPass.canFinish(active: [], blocked: [], hasQueuedInput: false))
    }

    func testRejectedNewInputStillWaitsForAlreadySubmittedCloudJob() {
        let running = saved()
        XCTAssertFalse(V4JobPollingPass.canFinish(active: [running], blocked: [],
            hasQueuedInput: true, submissionPaused: true))
        XCTAssertTrue(V4JobPollingPass.canFinish(active: [], blocked: [],
            hasQueuedInput: true, submissionPaused: true))
        XCTAssertFalse(V4JobPollingPass.canFinish(active: [], blocked: [],
            hasQueuedInput: true, submissionPaused: false))
    }

    func testPausedSubmissionDoesNotFreeOrPollQuarantinedRemoteWork() {
        let unknown = saved(), running = saved()
        XCTAssertTrue(V4JobPollingPass.canFinish(active: [unknown], blocked: [unknown.jobID],
            hasQueuedInput: true, submissionPaused: true))
        XCTAssertFalse(V4JobPollingPass.canFinish(active: [unknown, running], blocked: [unknown.jobID],
            hasQueuedInput: true, submissionPaused: true))
    }

    func testSubmissionSpecificFailuresDoNotRequireStoppingCloudPolling() {
        let failures: [Error] = [V4IntegrationError.unavailableModel, V4IntegrationError.resourceLimit,
            V4IntegrationError.invalidLocalMedia, V4IntegrationError.invalidResponse,
            V4IntegrationError.incompatibleBackend, V4IntegrationError.server(400),
            V4IntegrationError.server(403), V4IntegrationError.server(404),
            V4IntegrationError.server(409), V4IntegrationError.server(413), V4IntegrationError.server(422)]
        for error in failures { XCTAssertTrue(V4JobPollingPass.pausesOnlySubmission(error)) }
    }

    func testAccountCancellationTransientAndDiskFailuresRemainServiceWide() {
        let failures: [Error] = [V4IntegrationError.unauthorized, CancellationError(),
            V4IntegrationError.rateLimited(60), V4IntegrationError.backendUnavailable(["worker"]),
            V4IntegrationError.server(503), URLError(.timedOut), CocoaError(.fileWriteOutOfSpace)]
        for error in failures { XCTAssertFalse(V4JobPollingPass.pausesOnlySubmission(error)) }
    }
}

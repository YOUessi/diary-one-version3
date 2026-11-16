import Foundation
import Testing
@testable import DiaryOneInternal

struct APP118ImportPresentationTests {
    @Test func emptyLibraryHasNoPendingWorkIndicator() {
        #expect(LifeImportStatus.resolve(progress: nil, outcome: nil, storedItemCount: 0) == nil)
        #expect(LifeImportStatus.resolve(progress: nil, outcome: nil, storedItemCount: -1) == nil)
    }

    @Test func anActiveImportTakesPrecedenceOverEarlierFailure() {
        let value = LifeImportStatus.resolve(
            progress: .init(completed: 2, total: 5, phase: "copy"),
            outcome: .failed, storedItemCount: 40)
        #expect(value == .importing(completed: 2, total: 5))
        #expect(value?.progressFraction == 0.4)
        #expect(value?.isImporting == true)
    }

    @Test func unknownTotalsNeverPretendToHaveProgress() {
        let value = LifeImportStatus.resolve(progress: .idle, outcome: nil, storedItemCount: 0)
        #expect(value == .importing(completed: 0, total: 0))
        #expect(value?.progressFraction == nil)
        #expect(value?.detail(in: .english).contains("Nothing is being uploaded") == true)
    }

    @Test func progressIsClampedAndFailureOrCancellationStopIt() {
        #expect(LifeImportStatus.resolve(progress: .init(completed: 6, total: 5, phase: ""),
            outcome: nil, storedItemCount: 0)?.progressFraction == 1)
        #expect(LifeImportStatus.resolve(progress: nil, outcome: .failed, storedItemCount: 4) == .failed)
        #expect(LifeImportStatus.failed.progressFraction == nil)
        #expect(LifeImportStatus.resolve(progress: nil, outcome: .cancelled, storedItemCount: 4) == .cancelled)
        #expect(!LifeImportStatus.cancelled.isImporting)
    }

    @Test func duplicateOnlySelectionDoesNotClaimNewMedia() {
        let receipt = RawAssetImportReceipt(importedAssets: [], duplicateCount: 3)
        let value = LifeImportStatus.resolve(progress: nil, outcome: .imported(receipt), storedItemCount: 3)
        #expect(value == .imported(count: 0, duplicates: 3))
        #expect(value?.title(in: .english) == "Already on this iPhone")
        #expect(value?.detail(in: .english) == "3 duplicates skipped · Nothing uploaded")
    }

    @Test func relaunchUsesStoredCountAndNeverClaimsProcessing() {
        let value = LifeImportStatus.resolve(progress: nil, outcome: nil, storedItemCount: 12)
        #expect(value == .stored(count: 12))
        #expect(value?.title(in: .english) == "Media on this iPhone")
        #expect(value?.detail(in: .english) == "12 items · Memory generation is not connected")
        #expect(value?.detail(in: .simplifiedChinese) == "12 项素材 · 记忆生成服务尚未接入")
        #expect(value?.progressFraction == nil)
    }

    @Test func splashTimingMatchesTheAcceptedShortColdStart() {
        // Design standard S47 specifies both phases of the 2.5-second launch.
        #expect(NexleapLaunchTiming.holdMilliseconds == 2_300)
        #expect(NexleapLaunchTiming.fadeSeconds == 0.2)
    }

    @Test func nonActionableFailureAndCancellationDoNotInviteATap() {
        for status in [LifeImportStatus.failed, .cancelled] {
            #expect(status.detail(in: .english, hasDetailsAction: false) == "No partial selection was saved.")
            #expect(status.detail(in: .simplifiedChinese, hasDetailsAction: false) == "本次未保存部分素材。")
            #expect(status.detail(in: .english) == "No partial selection was saved.")
        }
    }

    @Test func actionableLifeFailureAndCancellationRetainTheirDestinationHints() {
        #expect(LifeImportStatus.failed.detail(in: .english, hasDetailsAction: true) == "No partial selection was saved. Tap to try again.")
        #expect(LifeImportStatus.failed.detail(in: .simplifiedChinese, hasDetailsAction: true) == "本次未保存部分素材，轻点重新选择。")
        #expect(LifeImportStatus.cancelled.detail(in: .english, hasDetailsAction: true) == "No partial selection was saved. Tap for details.")
        #expect(LifeImportStatus.cancelled.detail(in: .simplifiedChinese, hasDetailsAction: true) == "本次未保存部分素材，轻点查看详情。")
    }
}

import Testing
@testable import DiaryOneInternal

struct Build1ProductUIContractTests {
    private func capture(_ id: String, _ kind: CapturedMediaKind, source: CapturedItemSource = .manualCapture) -> CapturedItemVM {
        CapturedItemVM(id: id, source: source, mediaKind: kind, accessibilityLabel: "Test capture")
    }

    @Test func capturedSummaryIsTruthfullyEmpty() {
        let summary = CapturedByYouSummary(items: [])
        #expect(summary.items.isEmpty)
        #expect(summary.countLabel == "0 photos · 0 videos")
    }

    @Test func capturedSummaryUsesExplicitKindsNotAccessibilityCopy() {
        let summary = CapturedByYouSummary(items: [capture("photo", .photo), capture("video", .video)])
        #expect(summary.photoCount == 1)
        #expect(summary.videoCount == 1)
        #expect(summary.countLabel == "1 photo · 1 video")
    }

    @Test func capturedSummaryCountsAllItemsNotJustPreviewSlots() {
        let items = (0..<8).map { capture("photo-\($0)", .photo) } + (0..<5).map { capture("video-\($0)", .video) }
        let summary = CapturedByYouSummary(items: items)
        #expect(summary.items.count == 13)
        #expect(summary.items.prefix(4).count == 4)
        #expect(summary.countLabel == "8 photos · 5 videos")
    }

    @Test func capturedSummaryExcludesAlbumTestsAndUnqualifiedDeviceSources() {
        let summary = CapturedByYouSummary(items: [
            capture("album-photo", .photo, source: .photoLibraryTest),
            capture("manual-video", .video),
            capture("device-photo", .photo, source: .deviceCapture),
            capture("album-video", .video, source: .photoLibraryTest),
            capture("manual-photo", .photo)
        ])
        #expect(summary.items.map(\.id) == ["manual-video", "manual-photo"])
        #expect(summary.countLabel == "1 photo · 1 video")
    }

    @Test func albumOnlyDoesNotCreateCapturedOriginals() {
        let summary = CapturedByYouSummary(items: [capture("album", .video, source: .photoLibraryTest)])
        #expect(summary.items.isEmpty)
        #expect(summary.countLabel == "0 photos · 0 videos")
    }

    @Test func capturedFixturesDeclareTheirActualMediaCount() {
        let summary = CapturedByYouSummary(items: ProductDependencies.build1.memoryRepository.capturedByYou)
        #expect(summary.countLabel == "4 photos · 0 videos")
    }

    @Test func buildOneHasExactlyFourCanonicalRootTabs() {
        #expect(ProductTab.allCases.map(\.rawValue) == ["Diary", "Memory", "Device", "Account"])
    }

    @Test func capturedByYouContainsOnlyManualCaptureFixtures() {
        let captured = ProductDependencies.build1.memoryRepository.capturedByYou

        #expect(!captured.isEmpty)
        #expect(captured.allSatisfy { $0.source == .manualCapture })
        #expect(captured.allSatisfy { $0.source != .photoLibraryTest })
    }

    @Test func buildOneDeviceStateIsTruthfullyDisconnected() {
        let status = ProductDependencies.build1.deviceGateway.status

        #expect(status.connection == .disconnected)
        #expect(status.connectionLabel == "Not connected")
        #expect(status.availabilityLabel == "Unavailable")
        #expect(status.rows.allSatisfy { $0.value == "Unavailable" })
        #expect(!status.canSync)
        #expect(!status.canOpenAutomaticCapture)
        #expect(!status.canOpenSettings)
    }

    @Test func buildOneAccountUsesAStableExampleIdentity() {
        let profile = ProductDependencies.build1.accountRepository.profile

        #expect(profile.displayName == "Gordon")
        #expect(profile.email == "gordon@example.com")
        #expect(profile.email.hasSuffix("@example.com"))
    }

    @Test func goldenDiaryFixtureHasStableUniqueIdentifiers() {
        let days = ProductDependencies.build1.memoryRepository.diaryDays
        let dayIDs = days.map(\.id)
        let itemIDs = days.flatMap { $0.items.map(\.id) }

        #expect(Set(dayIDs).count == dayIDs.count)
        #expect(Set(itemIDs).count == itemIDs.count)
        #expect(days.first?.heading == "Today")
        #expect(days.first?.canShare == true)
    }
}

import Foundation
import Testing
@testable import DiaryOneInternal

@MainActor
struct Nexleap1029SettingsTests {
    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Nexleap1029-\(UUID())").appendingPathComponent("preferences.json")
    }

    @Test func physicalDialCyclesFourPositionsInBothDirections() {
        #expect(NexleapCaptureMode.photo.moved(by: 1) == .video15)
        #expect(NexleapCaptureMode.photo.moved(by: -1) == .longVideo)
        #expect(NexleapCaptureMode.longVideo.moved(by: 1) == .photo)
        #expect(NexleapCaptureMode.photo.moved(by: 4) == .photo)
        #expect(NexleapCaptureMode.video30.moved(by: -9) == .video15)
        #expect(NexleapCaptureMode.photo.moved(by: Int.min).rawValue >= 0)
        #expect(NexleapCaptureMode.allCases.count == 4)
        #expect(NexleapLongVideoDuration.allCases.map(\.rawValue) == [120, 300])
        #expect(NexleapDialPreferences.degreesPerStep == 20)
    }

    @Test func unknownStorageNeverBecomesEmptyAndInvalidReadingsAreHidden() {
        #expect(NexleapStorageReading.unknown.display == "— / —")
        #expect(NexleapStorageReading(usedGB: 0, totalGB: 60).fraction == 0)
        #expect(NexleapStorageReading(usedGB: 70, totalGB: 60).fraction == 1)
        #expect(NexleapStorageReading(usedGB: -1, totalGB: 60).fraction == nil)
        #expect(NexleapStorageReading(usedGB: .nan, totalGB: 60).fraction == nil)
        #expect(NexleapStorageReading(usedGB: 1, totalGB: 0).fraction == nil)
    }

    @Test func catalogUsesConfirmedUSDMonthlyPrices() {
        #expect(NexleapStoragePlan.catalog.map(\.monthlyUSD) == [0, 5, 8])
        #expect(NexleapStoragePlan.catalog.map(\.capacityLabel) == ["60 GB", "500 GB", "1 TB"])
        #expect(Set(NexleapStoragePlan.catalog.map(\.id)).count == 3)
    }

    @Test func searchUsesStableInterestIDsAcrossBothLanguages() {
        let fishing = NexleapInterest.catalog.first { $0.id == "fishing" }!
        #expect(fishing.matches(" Fishing "))
        #expect(fishing.matches("钓鱼"))
        #expect(!fishing.matches("Hiking"))
        #expect(NexleapInterest.catalog.allSatisfy { $0.matches(" ") })
    }

    @Test func oldPreferenceNotesSurviveInterestSelectionAndRoundTrip() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let id = UUID()
        let old = "{\"schemaVersion\":1,\"items\":[{\"id\":\"\(id.uuidString)\",\"title\":\"Family\",\"statement\":\"Dinner with my parents\"}]}"
        try Data(old.utf8).write(to: file)
        let store = LocalMemoryPreferencesStore(fileURL: file)
        #expect(store.selectedInterestIDs.isEmpty)
        #expect(store.items.count == 1)
        #expect(store.saveInterests(["fishing", "cycling"]))
        let backup = file.deletingPathExtension().appendingPathExtension("pre-1029-v1.json")
        #expect(try Data(contentsOf: backup) == Data(old.utf8))
        let record = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        #expect(record["schemaVersion"] as? Int == 2)
        let reopened = LocalMemoryPreferencesStore(fileURL: file)
        #expect(reopened.items.first?.id == id)
        #expect(reopened.items.first?.statement == "Dinner with my parents")
        #expect(reopened.selectedInterestIDs == ["fishing", "cycling"])
        #expect(reopened.upsert(LocalMemoryPreference(id: id, title: "Family", statement: "Sunday dinner")))
        #expect(LocalMemoryPreferencesStore(fileURL: file).selectedInterestIDs == ["fishing", "cycling"])
        #expect(reopened.delete(id: id))
        #expect(LocalMemoryPreferencesStore(fileURL: file).selectedInterestIDs == ["fishing", "cycling"])
    }

    @Test func failedInterestSavePreservesNotesSelectionsAndExactBytes() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let seed = LocalMemoryPreferencesStore(fileURL: file)
        #expect(seed.saveInterests(["running"]))
        let before = try Data(contentsOf: file)
        let failing = LocalMemoryPreferencesStore(fileURL: file) { _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        #expect(!failing.saveInterests(["cycling"]))
        #expect(failing.selectedInterestIDs == ["running"])
        #expect(try Data(contentsOf: file) == before)
        #expect(!seed.saveInterests(["invented_interest"]))
        #expect(try Data(contentsOf: file) == before)
    }
}

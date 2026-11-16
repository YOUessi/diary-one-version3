import Foundation
import Testing
@testable import DiaryOneInternal

@MainActor
struct APP117PresentationTests {
    @Test func displayedNamesDoNotChangePersistentRouting() {
        #expect(ProductTab.diary.rawValue == "Diary")
        #expect(ProductTab.diary.displayTitle == "Life")
        #expect(D1AccessibilityID.tab(.diary) == "tab.diary")
        // The native tab symbols mirror the B glyphs in design standard S10.
        #expect(ProductTab.diary.systemSymbol == "square.grid.2x2")
        #expect(ProductTab.memory.systemSymbol == "square.stack")
        #expect(ProductTab.device.systemSymbol == "link")
        #expect(ProductTab.account.systemSymbol == nil)
    }

    @Test func disconnectedAndConnectingNeverExposeAStaleBattery() {
        for connection in [DeviceIdentityPresentation.Connection.disconnected, .connecting] {
            let value = DeviceIdentityPresentation(connection: connection, batteryPercent: 82, isCharging: true)
            #expect(value.batteryPercent == nil)
            #expect(value.batteryLabel == "—")
            #expect(!value.isCharging)
            #expect(value.batterySymbol == "battery.0percent")
        }
    }

    @Test func invalidBatteryFailsClosedButZeroIsValid() {
        for percent in [-1, 101] {
            let value = DeviceIdentityPresentation(connection: .connected, batteryPercent: percent, isCharging: true)
            #expect(value.batteryPercent == nil)
            #expect(!value.isCharging)
        }
        #expect(DeviceIdentityPresentation(connection: .connected, batteryPercent: 0).batteryLabel == "0%")
        #expect(DeviceIdentityPresentation(connection: .connected, batteryPercent: 100).batterySymbol == "battery.100percent")
        #expect(DeviceIdentityPresentation(connection: .connected, batteryPercent: 54, isCharging: true).batterySymbol == "battery.100percent.bolt")
    }

    @Test func previewCyclesDoNotChangeGatewayOrPersistValues() {
        let preview = DevicePreviewController()
        let gateway = ProductDependencies.build1.deviceGateway
        let baseline = gateway.status
        #expect(preview.presentation.batteryPercent == 82)
        preview.cycleBattery()
        #expect(preview.presentation.batteryPercent == 15)
        preview.cycleBattery()
        #expect(preview.presentation.isCharging)
        preview.cycleConnection()
        #expect(preview.presentation == .disconnected)
        preview.cycleBattery()
        #expect(preview.presentation == .disconnected)
        preview.cycleConnection()
        #expect(preview.presentation.connection == .connecting)
        preview.cycleConnection()
        #expect(preview.presentation.batteryPercent == 82)
        #expect(gateway.status == baseline)
        #expect(gateway.status.connection == .disconnected)
        #expect(DevicePreviewController().presentation.batteryPercent == 82)
    }

    @Test func legacyTopicsDoNotBecomeLifestyleSeries() {
        #expect(ProductDependencies.build1.memoryRepository.lifestyleSeries.isEmpty)
    }

    @Test func lifestyleEvidenceIsExplicitAndNotInferredFromTags() {
        let missing = LifestyleSeriesVM(id: "fishing", title: "Fishing days", summary: "", evidence: [])
        #expect(!missing.hasTraceableEvidence)
        let evidence = [LifestyleEvidenceVM(memoryID: "chapter-1", dayID: "2026-10-20", title: "By the lake"),
                        LifestyleEvidenceVM(memoryID: "chapter-2", dayID: "2026-10-23", title: "Morning fishing")]
        let series = LifestyleSeriesVM(id: "fishing", title: "Fishing days", summary: "At the water, again.", evidence: evidence)
        #expect(series.hasTraceableEvidence)
        #expect(series.distinctDayCount == 2)
        #expect(series.evidence.map(\.id) == ["2026-10-20/chapter-1", "2026-10-23/chapter-2"])
    }
}

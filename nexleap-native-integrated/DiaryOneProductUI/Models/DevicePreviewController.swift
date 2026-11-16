#if DEBUG
import SwiftUI

/// Session-memory fixtures only. Never uses DeviceGateway, Bluetooth, networking,
/// storage or telemetry. The entire type and injection key are absent in Release.
@Observable
final class DevicePreviewController {
    private(set) var presentation = DeviceIdentityPresentation(connection: .connected, batteryPercent: 82)
    private(set) var newRecordingCount = 12

    func previewSync() {
        guard presentation.connection == .connected else { return }
        newRecordingCount = 0
    }

    func cycleConnection() {
        switch presentation.connection {
        case .connected: presentation = .disconnected
        case .disconnected: presentation = .init(connection: .connecting)
        case .connecting: presentation = .init(connection: .connected, batteryPercent: 82)
        }
    }

    func cycleBattery() {
        guard presentation.connection == .connected else { return }
        if presentation.isCharging {
            presentation = .init(connection: .connected, batteryPercent: 82)
        } else if presentation.batteryPercent == 82 {
            presentation = .init(connection: .connected, batteryPercent: 15)
        } else {
            presentation = .init(connection: .connected, batteryPercent: 54, isCharging: true)
        }
    }
}

private struct DevicePreviewControllerKey: EnvironmentKey {
    static let defaultValue: DevicePreviewController? = nil
}

extension EnvironmentValues {
    var devicePreviewController: DevicePreviewController? {
        get { self[DevicePreviewControllerKey.self] }
        set { self[DevicePreviewControllerKey.self] = newValue }
    }
}
#endif

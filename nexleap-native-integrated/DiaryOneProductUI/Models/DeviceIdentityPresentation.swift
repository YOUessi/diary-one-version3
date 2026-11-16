import Foundation

/// Read-only display state. The live gateway currently supports disconnected only.
/// Unknown/stale battery readings must never be represented as a percentage.
struct DeviceIdentityPresentation: Equatable, Sendable {
    enum Connection: String, CaseIterable, Sendable {
        case disconnected, connecting, connected
        var label: String {
            switch self {
            case .disconnected: "Not connected"
            case .connecting: "Connecting"
            case .connected: "Connected"
            }
        }
    }

    let connection: Connection
    private let reading: Int?
    private let chargingReading: Bool

    init(connection: Connection, batteryPercent: Int? = nil, isCharging: Bool = false) {
        self.connection = connection
        reading = batteryPercent.flatMap { (0...100).contains($0) ? $0 : nil }
        chargingReading = isCharging
    }

    static let disconnected = Self(connection: .disconnected)
    var batteryPercent: Int? { connection == .connected ? reading : nil }
    var isCharging: Bool { batteryPercent != nil && chargingReading }
    var batteryLabel: String { batteryPercent.map { "\($0)%" } ?? "—" }
    var batterySymbol: String {
        guard let percent = batteryPercent else { return "battery.0percent" }
        if isCharging { return "battery.100percent.bolt" }
        switch percent {
        case 0...20: return "battery.0percent"
        case 21...40: return "battery.25percent"
        case 41...65: return "battery.50percent"
        case 66...90: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

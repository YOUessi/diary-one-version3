import SwiftUI

/// Static telemetry in a real app. Only an explicitly injected DEBUG preview
/// provides the optional callbacks; this view owns no hardware/network state.
struct DeviceIdentityStatusRow: View {
    let presentation: DeviceIdentityPresentation
    var onConnectionTap: (() -> Void)? = nil
    var onBatteryTap: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: D1Spacing.small) {
            if let onConnectionTap {
                Button(action: onConnectionTap) { connectionLabel }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("device.preview.connection")
                    .accessibilityHint("Change the preview connection state")
            } else {
                connectionLabel
                    .accessibilityIdentifier("device.connection.status")
            }

            Rectangle().fill(Color.d1BorderSubtle).frame(width: 1, height: 12)
                .accessibilityHidden(true)

            if let onBatteryTap {
                Button(action: onBatteryTap) { batteryLabel }
                    .buttonStyle(.plain)
                    .disabled(presentation.connection != .connected)
                    .accessibilityIdentifier("device.preview.battery")
                    .accessibilityHint("Change the preview battery state")
            } else {
                batteryLabel
                    .accessibilityIdentifier("device.battery.status")
            }
        }
        .font(.d1Caption)
        .frame(maxWidth: .infinity, minHeight: 44)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: presentation)
    }

    private var connectionLabel: some View {
        HStack(spacing: 5) {
            connectionIcon
                .font(.system(size: 14, weight: .medium))
                .frame(width: 18, height: 18)
                .foregroundStyle(connectionColor)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(presentation.connection.label))
                .foregroundStyle(connectionColor)
                .lineLimit(1)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var connectionIcon: some View {
        if presentation.connection == .disconnected {
            Image("D1ConnectionBroken")
                .renderingMode(.template).resizable().scaledToFit()
        } else {
            Image(systemName: presentation.connection == .connected ? "link" : "arrow.triangle.2.circlepath")
        }
    }

    private var batteryLabel: some View {
        HStack(spacing: 5) {
            Image(systemName: presentation.batterySymbol)
                .font(.system(size: 17, weight: .regular))
                .frame(width: 23, height: 18)
                .foregroundStyle(batteryColor)
                .accessibilityHidden(true)
            Text(verbatim: presentation.batteryLabel)
                .monospacedDigit()
                .foregroundStyle(Color.d1TextSecondary)
                .frame(minWidth: 30, alignment: .leading)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.isCharging ? Text("Battery, charging") : Text("Battery"))
        .accessibilityValue(presentation.batteryPercent == nil ? Text("Not provided") : Text(verbatim: presentation.batteryLabel))
    }

    private var connectionColor: Color {
        switch presentation.connection {
        case .connected: .d1StatusSuccess
        case .connecting: .d1StatusWarning
        case .disconnected: .d1StatusDanger
        }
    }

    private var batteryColor: Color {
        guard let percent = presentation.batteryPercent else { return .d1TextTertiary }
        if presentation.isCharging { return .d1StatusSuccess }
        return percent <= 20 ? .d1StatusWarning : .d1TextSecondary
    }
}

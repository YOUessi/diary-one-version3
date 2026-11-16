import SwiftUI

/// Settings can be explored and local choices edited before hardware integration.
/// Values requiring a device are deliberately unknown, never fixture values.
struct DeviceSettingsView: View {
    @AppStorage(LocalDevicePreferences.automaticCaptureKey) private var automaticCapture = false
    @AppStorage(LocalDevicePreferences.deviceNameKey) private var deviceName = LocalDevicePreferences.defaultName
    @State private var editingName = false

    var body: some View {
        Form {
            Section {
                Button { editingName = true } label: {
                    DeviceSettingsRow(title: "Device name", value: LocalDevicePreferences.displayName(deviceName), localizesValue: false, showsChevron: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("device.settings.name")

                NavigationLink {
                    DeviceConnectionInformationView()
                } label: {
                    DeviceSettingsRow(title: "Connection & permissions", value: "Not connected")
                }
                .accessibilityIdentifier("device.settings.connection")

                NavigationLink {
                    DeviceStorageInformationView()
                } label: {
                    DeviceSettingsRow(title: "Storage & recordings")
                }
                .accessibilityIdentifier("device.settings.storage")
            }
            .listRowBackground(Color.d1BackgroundElevated)

            Section {
                DeviceAutomaticCaptureControl(isOn: $automaticCapture)
                    .padding(.vertical, D1Spacing.micro)
            }
            .listRowBackground(Color.d1BackgroundElevated)

            Section {
                NavigationLink {
                    DeviceFirmwareInformationView()
                } label: {
                    DeviceSettingsRow(title: "Firmware")
                }
                .accessibilityIdentifier("device.settings.firmware")
                NavigationLink {
                    DeviceAboutView()
                } label: {
                    DeviceSettingsRow(title: "About Nexleap One")
                }
                .accessibilityIdentifier("device.settings.about")
                NavigationLink {
                    DeviceHelpView()
                } label: {
                    DeviceSettingsRow(title: "Device help")
                }
                .accessibilityIdentifier("device.settings.help")
            } footer: {
                Text("Device readings will appear after a real device connection. No hardware values are simulated.")
                    .font(.subheadline)
                    .foregroundStyle(Color.d1TextSecondary)
            }
            .listRowBackground(Color.d1BackgroundElevated)
        }
        .d1DeviceSettingsSurface(title: "Device Settings")
        .accessibilityIdentifier("device.settings.screen")
        .sheet(isPresented: $editingName) {
            NavigationStack {
                DeviceNameEditorView(initialName: LocalDevicePreferences.displayName(deviceName)) { saved in
                    deviceName = saved
                }
            }
        }
    }
}

private struct DeviceSettingsRow: View {
    let title: LocalizedStringKey
    var value: String? = nil
    var localizesValue = true
    var showsChevron = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: D1Spacing.content) {
                Text(title).font(.d1Body)
                Spacer(minLength: D1Spacing.compact)
                trailingValue
                chevron
            }
            VStack(alignment: .leading, spacing: D1Spacing.micro) {
                HStack {
                    Text(title).font(.d1Body)
                    Spacer(minLength: D1Spacing.compact)
                    chevron
                }
                trailingValue
            }
        }
        .frame(minHeight: 38)
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var trailingValue: some View {
        if let value {
            (localizesValue ? Text(LocalizedStringKey(value)) : Text(verbatim: value))
                .font(.d1Caption)
                .foregroundStyle(Color.d1TextSecondary)
                .multilineTextAlignment(.trailing)
        }
    }

    @ViewBuilder private var chevron: some View {
        if showsChevron {
            Image("D1SettingsChevron")
                .renderingMode(.template)
                .frame(width: 16, height: 16)
                .foregroundStyle(Color.d1TextSecondary)
                .accessibilityHidden(true)
        }
    }
}

struct DeviceConnectionInformationView: View {
    var body: some View {
        Form {
            Section {
                LabeledContent("Connection") { Text("Not connected") }
                LabeledContent("Bluetooth") { Text("Not checked") }
                LabeledContent("Local network") { Text("Not checked") }
            } footer: {
                Text("This screen does not request Bluetooth or local network access. Permission status has not been checked.")
            }
            .listRowBackground(Color.d1BackgroundElevated)
            Section {
                Text("Turn on Nexleap One and keep it nearby.")
                Text("Device pairing is not connected in this app build. Your device remains disconnected; no pairing or sync has started.")
                    .foregroundStyle(Color.d1TextSecondary)
                Text("Your Automatic Capture choice is saved on this phone only. It is not a command sent to your device.")
                    .foregroundStyle(Color.d1TextSecondary)
            }
            .listRowBackground(Color.d1BackgroundElevated)
        }
        .d1DeviceSettingsSurface(title: "Connection & permissions")
        .accessibilityIdentifier("device.connection.information")
    }
}

private struct DeviceStorageInformationView: View {
    var body: some View {
        Form {
            Section {
                LabeledContent("Device storage used", value: "—")
                LabeledContent("New recordings", value: "—")
                LabeledContent("Synced recordings", value: "—")
            } footer: {
                Text("Connect a device to read its storage and recordings.")
            }
            .listRowBackground(Color.d1BackgroundElevated)
            Section {
                Text("Sync copies recordings to your phone. It does not delete device originals or upload recordings to the cloud.")
            }
            .listRowBackground(Color.d1BackgroundElevated)
        }
        .d1DeviceSettingsSurface(title: "Storage & recordings")
        .accessibilityIdentifier("device.storage.information")
    }
}

private struct DeviceFirmwareInformationView: View {
    @State private var showingRequirements = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Installed version", value: "—")
                Text("The app has not read a firmware version from a device.")
                    .foregroundStyle(Color.d1TextSecondary)
                Button("Check for updates") { showingRequirements = true }
                    .accessibilityIdentifier("device.firmware.check")
            }
            .listRowBackground(Color.d1BackgroundElevated)
        }
        .d1DeviceSettingsSurface(title: "Firmware")
        .alert("Connect a device first", isPresented: $showingRequirements) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Firmware checking requires a device connection and an update service. Neither is connected in this build; no update check or installation has started.")
        }
    }
}

private struct DeviceAboutView: View {
    var body: some View {
        Form {
            Section {
                Image("D1NexleapDevice")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .frame(height: 160)
                    .accessibilityLabel("Nexleap One wearable camera and headphones")
                LabeledContent("Model", value: "Nexleap One")
                LabeledContent("Serial number", value: "—")
            } footer: {
                Text("The product image is a design render, not a connection status. The serial number must be read from a connected device.")
            }
            .listRowBackground(Color.d1BackgroundElevated)
        }
        .d1DeviceSettingsSurface(title: "About Nexleap One")
    }
}

private struct DeviceHelpView: View {
    var body: some View {
        Form {
            Section("Connection") {
                Text("Keep Nexleap One nearby and powered on. Device pairing is not connected in this build.")
            }
            .listRowBackground(Color.d1BackgroundElevated)
            Section("Automatic Capture") {
                Text("Choose on or off. This app saves your choice locally; a device acknowledgment is required before it can be shown as applied.")
            }
            .listRowBackground(Color.d1BackgroundElevated)
            Section("Recordings and privacy") {
                Text("Sync copies recordings to your phone. Device sync and cloud upload are separate actions. Importing a selected photo or video does not authorize an upload.")
            }
            .listRowBackground(Color.d1BackgroundElevated)
        }
        .d1DeviceSettingsSurface(title: "Device help")
    }
}

private struct DeviceNameEditorView: View {
    let initialName: String
    let onSave: (String) -> Void
    @State private var draft: String
    @State private var confirmingDiscard = false
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool

    init(initialName: String, onSave: @escaping (String) -> Void) {
        self.initialName = initialName
        self.onSave = onSave
        _draft = State(initialValue: initialName)
    }

    private var hasChanges: Bool { draft != initialName }
    private var validName: String? { LocalDevicePreferences.validatedName(draft) }

    var body: some View {
        Form {
            Section {
                TextField("Device name", text: $draft)
                    .focused($nameFocused)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { nameFocused = false }
                    .accessibilityIdentifier("device.name.field")
            } footer: {
                VStack(alignment: .leading, spacing: D1Spacing.compact) {
                    Text("Saved on this phone only. The physical device is not renamed.")
                    if validName == nil {
                        Text("Use 1–32 characters without line breaks.")
                            .accessibilityIdentifier("device.name.validation")
                    }
                }
            }
            .listRowBackground(Color.d1BackgroundElevated)
        }
        .d1DeviceSettingsSurface(title: "Device name")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    nameFocused = false
                    if hasChanges { confirmingDiscard = true } else { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    guard let validName else { return }
                    onSave(validName)
                    dismiss()
                }
                .disabled(validName == nil || !hasChanges)
                .accessibilityIdentifier("device.name.save")
            }
        }
        .interactiveDismissDisabled(hasChanges)
        .background(SheetDismissAttemptObserver(blocked: hasChanges, onAttempt: {
            nameFocused = false
            confirmingDiscard = true
        }))
        .confirmationDialog("Discard unsaved changes?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
    }
}

private extension View {
    func d1DeviceSettingsSurface(title: LocalizedStringKey) -> some View {
        d1SettingsSurface(title: Text(title))
    }
}

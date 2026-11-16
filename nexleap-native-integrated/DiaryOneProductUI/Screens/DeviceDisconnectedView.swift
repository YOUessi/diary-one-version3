import SwiftUI

/// Nexleap-1029. Hardware state is reported independently of local choices and demo content.
struct DeviceDisconnectedView: View {
    let status: DeviceStatusVM
    var onImportMedia: (() -> Void)? = nil
    var onToggleDemo: (() -> Void)? = nil
    var demoIsActive = false
    @Environment(\.locale) private var locale

    @AppStorage(LocalDevicePreferences.automaticCaptureKey) private var automaticCapture = false
    @AppStorage(LocalDevicePreferences.deviceNameKey) private var deviceName = LocalDevicePreferences.defaultName
    @State private var showingConnectionHelp = false
    @State private var showingDial = false
    private var language: D1AppLanguage { locale.language.languageCode?.identifier == "zh" ? .simplifiedChinese : .english }
    private func copy(_ en: String, _ zh: String) -> String { language.text(en, zh) }
    #if DEBUG
    @Environment(\.devicePreviewController) private var previewController
    #endif

    private var identityPresentation: DeviceIdentityPresentation {
        #if DEBUG
        if let previewController { return previewController.presentation }
        #endif
        switch status.connection {
        case .disconnected: return .disconnected
        }
    }

    private var connectionPreviewAction: (() -> Void)? {
        #if DEBUG
        if let previewController { return { previewController.cycleConnection() } }
        #endif
        return nil
    }

    private var batteryPreviewAction: (() -> Void)? {
        #if DEBUG
        if let previewController { return { previewController.cycleBattery() } }
        #endif
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: D1Spacing.content) {
                Text(copy("Device", "设备"))
                    .font(.d1LargeTitle)
                    .accessibilityIdentifier("screen.device.title")

                VStack(spacing: D1Spacing.compact) {
                    Image("D1NexleapDevice")
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .frame(height: 190)
                        .accessibilityLabel("Nexleap One wearable camera and headphones")

                    DeviceIdentityStatusRow(presentation: identityPresentation,
                                            onConnectionTap: connectionPreviewAction,
                                            onBatteryTap: batteryPreviewAction)

                    Text(LocalDevicePreferences.displayName(deviceName))
                        .font(.d1CoverTitle)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("device.product.name")

                }
                .frame(maxWidth: .infinity)

                recordingCard

                VStack(spacing: 0) {
                    HStack(alignment: .top, spacing: 24) {
                        storageStatus(title: copy("Device", "设备"), icon: "NexleapDeviceStorageIcon", reading: .unknown)
                        storageStatus(title: copy("Cloud", "云端"), icon: "NexleapCloudStorageIcon", reading: demoIsActive
                            ? NexleapStorageReading(usedGB: 12.4, totalGB: 60) : .unknown)
                    }
                    .padding(.vertical, 14)
                    Divider().overlay(Color.d1BorderSubtle)
                    DeviceAutomaticCaptureControl(isOn: $automaticCapture, compact: true)
                    Divider().overlay(Color.d1BorderSubtle)
                    Button { showingDial = true } label: {
                        HStack {
                            Text(copy("Left Dial", "左侧圆盘")).font(.d1Description)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Color.d1TextSecondary)
                        }
                        .frame(minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("device.leftDial")
                }
                .padding(.horizontal, 16)
                // Injected only by the internal app. It is not a cloud-consent control.
                if let onImportMedia {
                    Button(action: onImportMedia) {
                        Text(copy("Import media (test)", "导入素材（测试）"))
                            .font(.d1Caption)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.d1TextSecondary)
                    .accessibilityIdentifier("device.import.test")
                }
                if let onToggleDemo {
                    Button(action: onToggleDemo) {
                        Text(locale.language.languageCode?.identifier == "zh" ?
                             (demoIsActive ? "切换到本机导入资料" : "查看演示内容") :
                             (demoIsActive ? "View my imported library" : "Explore demo content"))
                            .font(.d1Caption).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.plain).foregroundStyle(Color.d1TextSecondary)
                    .accessibilityIdentifier("device.demo.toggle")
                }
                Text(copy("Firmware", "固件") + "  " + firmwareVersion)
                    .font(.d1Metadata).foregroundStyle(Color.d1TextSecondary)
                    .frame(maxWidth: .infinity).padding(.bottom, 4)
                    .accessibilityIdentifier("device.firmware")

            }
            .padding(.horizontal, D1Spacing.screen)
            .padding(.top, D1Spacing.content)
            .padding(.bottom, D1Spacing.section)
        }
        .scrollIndicators(.hidden)
        .d1ScreenBackground()
        .accessibilityIdentifier(D1AccessibilityID.deviceScreen)
        .d1BackdropBlur(active: showingDial)
        .preference(key: D1ModalBackdropPreference.self, value: showingDial || showingConnectionHelp)
        .sheet(isPresented: $showingDial) { NexleapLeftDialSheet(language: language) }
        .sheet(isPresented: $showingConnectionHelp) {
            NavigationStack {
                DeviceConnectionInformationView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(copy("Done", "完成")) { showingConnectionHelp = false }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private var firmwareVersion: String {
        #if DEBUG
        if previewController != nil { return "1.0.3" }
        #endif
        return "—"
    }

    private func storageStatus(title: String, icon: String, reading: NexleapStorageReading) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(icon).renderingMode(.template).resizable().scaledToFit().frame(width: 12, height: 12)
                Text(title).font(.d1Metadata)
            }.foregroundStyle(Color.d1TextSecondary)
            Text(reading.display).font(.d1CompactAction).lineLimit(1).minimumScaleFactor(0.8)
            GeometryReader { geometry in
                Rectangle().fill(Color.d1BorderSubtle)
                    .overlay(alignment: .leading) {
                        if let fraction = reading.fraction {
                            Rectangle().fill(Color.d1TextSecondary).frame(width: geometry.size.width * fraction)
                        }
                    }
            }.frame(height: 2).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var recordingCard: some View {
        #if DEBUG
        if let previewController, identityPresentation.connection != .disconnected {
            VStack(alignment: .leading, spacing: D1Spacing.compact) {
                if identityPresentation.connection == .connecting {
                    Text(copy("Connecting", "正在连接")).font(.d1Settings.weight(.semibold))
                    Text(copy("Keep your device nearby to connect.", "请将设备保持在附近。"))
                        .font(.d1Description).foregroundStyle(Color.d1TextSecondary)
                } else if previewController.newRecordingCount > 0 {
                    Text(copy("\(previewController.newRecordingCount) new recordings", "\(previewController.newRecordingCount) 段新素材"))
                        .font(.d1Settings.weight(.semibold))
                    Text(copy("Bring these moments to your phone.", "将这些瞬间带到手机中。"))
                        .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                    Button { previewController.previewSync() } label: {
                        Text(copy("Sync recordings", "同步素材"))
                            .font(.d1CompactAction)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.d1ButtonInk)
                        .background(Color.d1TextPrimary, in: RoundedRectangle(cornerRadius: D1Radius.media))
                        .accessibilityIdentifier("device.preview.sync")
                } else {
                    Text(copy("All recordings synced", "素材已全部同步")).font(.d1Settings.weight(.semibold))
                    Text(copy("New recordings will appear here.", "新的素材会显示在这里。"))
                        .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(D1Spacing.content)
            .background(Color.d1BackgroundSubtle, in: RoundedRectangle(cornerRadius: D1Radius.sheet))
        } else {
            disconnectedCard
        }
        #else
        disconnectedCard
        #endif
    }

    private var disconnectedCard: some View {
        VStack(alignment: .leading, spacing: D1Spacing.compact) {
            Text(copy("Your recordings, together.", "让记录汇聚于此。"))
                .font(.d1Settings.weight(.semibold))
            Text(copy("Connect Nexleap One to bring your recordings into the app.", "连接 Nexleap One，将拍摄的内容带入 App。"))
                .font(.d1Description)
                .foregroundStyle(Color.d1TextSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                showingConnectionHelp = true
            } label: {
                Text(copy("Connect device", "连接设备"))
                    .font(.d1CompactAction)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.d1ButtonInk)
            .background(Color.d1TextPrimary, in: RoundedRectangle(cornerRadius: D1Radius.media))
            .accessibilityIdentifier("device.connect")
        }
        .padding(D1Spacing.content)
        .background(Color.d1BackgroundSubtle, in: RoundedRectangle(cornerRadius: D1Radius.sheet))
    }
}

struct DeviceAutomaticCaptureControl: View {
    @Binding var isOn: Bool
    var compact = false
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: D1Spacing.micro) {
            Toggle(locale.language.languageCode?.identifier == "zh" ? "自动拍摄" : "Automatic capture", isOn: $isOn)
                .font(.d1Description)
                .tint(Color.d1TextPrimary)
                .frame(minHeight: 48)
                .accessibilityHint(locale.language.languageCode?.identifier == "zh" ? "仅保存本机选项，尚未应用到设备" : "Saves a local choice; not yet applied to a device")
                .accessibilityIdentifier("device.automaticCapture")
            if !compact {
            Text(locale.language.languageCode?.identifier == "zh" ? "已保存在本机，尚未应用到设备。" : "Saved locally; not yet applied to a device.")
                .font(.d1Caption)
                .foregroundStyle(Color.d1TextSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("device.automaticCapture.scope")
            }
        }
    }
}

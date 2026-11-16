import SwiftUI

struct AccountLanguageView: View {
    let store: LocalDisplayPreferencesStore
    private var language: D1AppLanguage { store.snapshot.language }

    var body: some View {
        Form {
            Section {
                D1SettingsIntroduction(text: language.text(
                    "Choose the app language. Your own notes and profile are never translated.",
                    "选择应用语言。你的补记和个人资料不会被翻译。"))
            }
            Section {
                ForEach(D1AppLanguage.allCases) { option in
                    Button {
                        store.selectLanguage(option)
                    } label: {
                        HStack(spacing: D1Spacing.content) {
                            Text(option.nativeName).font(.d1Body)
                            Spacer()
                            if option == language {
                                Image(systemName: "checkmark").font(.body.weight(.medium))
                                    .foregroundStyle(Color.d1TextSecondary)
                            }
                        }
                        .foregroundStyle(Color.d1TextPrimary)
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(option == language ? .isSelected : [])
                    .accessibilityIdentifier("account.language.\(option.rawValue)")
                }
            }
            .listRowBackground(Color.d1BackgroundElevated)
            .listRowSeparator(.hidden)
            if let error = store.errorMessage {
                Section {
                    AccountSettingsError(message: error, retryTitle: language.text("Try Again", "重试")) {
                        store.reload()
                    }
                }
                .listRowBackground(Color.d1BackgroundElevated)
            }
        }
        .d1SettingsSurface(title: Text(verbatim: language.text("Language", "语言")))
        .accessibilityIdentifier("account.language.screen")
    }
}

/// Centered choice panel. Changing a color selection does not rebuild the root or media.
struct AccountAppearanceView: View {
    let store: LocalDisplayPreferencesStore
    let onClose: () -> Void
    @State private var presented = false
    @State private var closing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var language: D1AppLanguage { store.snapshot.language }

    var body: some View {
        ZStack {
            Color.clear.contentShape(Rectangle()).onTapGesture { close() }
                .accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                panel
                ScrollView { panel }
                    .scrollBounceBehavior(.basedOnSize)
            }
            .padding(.vertical, 16)
            .frame(maxWidth: 440)
            .scaleEffect(presented || reduceMotion ? 1 : 0.96)
            .opacity(presented ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Color.d1TextPrimary)
        // A real AX container prevents the screen identifier/modal trait from being
        // inherited by its first actionable child (the Close button).
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
        .onAppear { withAnimation(.easeOut(duration: reduceMotion ? 0.1 : 0.2)) { presented = true } }
        .accessibilityIdentifier("account.appearance.screen")
    }

    private var panel: some View {
    VStack(alignment: .leading, spacing: D1Spacing.content) {
        HStack {
            Text(language.text("Appearance", "外观")).font(.d1SectionTitle)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { close() } label: {
                Image(systemName: "xmark").font(.body)
                    .d1MinimumTouchTarget()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(language.text("Close", "关闭"))
            .accessibilityIdentifier("account.appearance.close")
        }
        Text(language.text(
            "Choose a comfortable view. Your photos and videos keep their original colors.",
            "选择舒适的显示外观。照片和视频保留原本的色彩。"))
            .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12),
                            count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(D1AppAppearance.allCases) { option in
                Button { store.selectAppearance(option) } label: {
                    appearanceOption(option)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.title(in: language))
                .accessibilityAddTraits(option == store.snapshot.appearance ? .isSelected : [])
                .accessibilityIdentifier("account.appearance.\(option.rawValue)")
            }
        }
        Text(language.text("Saved on this device. Exported media is unchanged.",
                           "仅保存在本机，不改变导出的素材。"))
            .font(.d1Metadata).foregroundStyle(Color.d1TextSecondary)
        if let error = store.errorMessage {
            AccountSettingsError(message: error, retryTitle: language.text("Try Again", "重试")) {
                store.reload()
            }
        }
    }
    .padding(D1Spacing.screen)
    .background(Color.d1BackgroundElevated, in: RoundedRectangle(cornerRadius: 20))
    .padding(.horizontal, D1Spacing.screen)
    }

    private func appearanceOption(_ option: D1AppAppearance) -> some View {
        VStack(spacing: 12) {
            AppearanceSchematic(appearance: option).accessibilityHidden(true)
            HStack(spacing: 7) {
                Text(option.title(in: language)).font(.d1Action)
                if store.snapshot.appearance == option {
                    Image(systemName: "checkmark").font(.caption.weight(.medium))
                        .foregroundStyle(Color.d1AccentFill)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 196)
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(store.snapshot.appearance == option ? Color.d1AccentFill : Color.d1BorderSubtle,
                        lineWidth: store.snapshot.appearance == option ? 2 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 14))
    }

    private func close() {
        guard !closing else { return }
        closing = true
        withAnimation(.easeIn(duration: reduceMotion ? 0.1 : 0.16)) { presented = false }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 100 : 160))
            onClose()
        }
    }
}

private struct AppearanceSchematic: View {
    let appearance: D1AppAppearance
    private var dark: Bool { appearance == .dark }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Capsule().fill(dark ? Color(white: 0.96) : Color(white: 0.09)).frame(width: 34, height: 6)
            RoundedRectangle(cornerRadius: 3)
                .fill(dark ? Color(red: 108 / 255, green: 89 / 255, blue: 72 / 255)
                           : Color(red: 217 / 255, green: 196 / 255, blue: 170 / 255))
                .frame(height: 52)
            Spacer(minLength: 0)
            RoundedRectangle(cornerRadius: 3)
                .fill(dark ? Color(white: 0.14) : .white).frame(height: 12)
        }
        .padding(8).frame(width: 76, height: 118)
        .background(dark ? Color.black : Color(red: 250 / 255, green: 249 / 255, blue: 246 / 255),
                    in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(white: 0.55), lineWidth: 1))
    }
}

private struct AccountSettingsError: View {
    let message: String
    let retryTitle: String
    let retry: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message).font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                .accessibilityIdentifier("account.settings.error")
            Button(retryTitle, action: retry).buttonStyle(D1NoteActionStyle())
        }
    }
}

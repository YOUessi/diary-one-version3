import SwiftUI

/// Figma Nexleap-1029 / Account. Profile header preserved; choices remain local.
struct AccountHomeView: View {
    let profile: AccountProfileVM
    let onProfileHold: (() -> Void)?
    var localProfile: LocalProfileSnapshot? = nil
    var profileLoadFailed = false
    var onEdit: (() -> Void)? = nil
    var onRetryProfile: (() -> Void)? = nil
    var displayPreferences: LocalDisplayPreferencesStore? = nil
    var onAppearancePresentedChanged: ((Bool) -> Void)? = nil
    @State private var showingAppearance = false
    @State private var showingLogout = false
    @AppStorage(LocalPhotoWatermarkPreferences.enabledKey) private var photoWatermark = LocalPhotoWatermarkPreferences.previewDefault
    @Environment(\.nexleapIdentity) private var identity

    private var language: D1AppLanguage { displayPreferences?.snapshot.language ?? .english }
    private func copy(_ en: String, _ zh: String) -> String { language.text(en, zh) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(copy("Account", "我的"))
                    .font(.d1LargeTitle)
                    .accessibilityIdentifier("screen.account.title")
                profileHero.padding(.top, 28).padding(.bottom, 24)
                VStack(spacing: 0) {
                    accountDivider
                    NavigationLink { NexleapStoragePlanView(language: language) } label: {
                        AccountSettingLabel(title: copy("Storage plan", "存储方案"), value: copy("60 GB · Free", "60 GB · 免费"), chevron: true)
                    }.accessibilityIdentifier("account.storage")

                    sectionTitle(copy("App settings", "应用设置"))
                    accountDivider
                    NavigationLink {
                        AccountNotificationsView(language: language, fileURL: displayPreferences?.notificationPreferencesURL)
                    } label: { AccountSettingLabel(title: copy("Notifications", "通知"), chevron: true) }
                    .accessibilityIdentifier("account.notifications")
                    accountDivider
                    if let displayPreferences {
                        NavigationLink { AccountLanguageView(store: displayPreferences) } label: {
                            AccountSettingLabel(title: copy("Language", "语言"), value: language.nativeName, chevron: true)
                        }.accessibilityIdentifier("account.language")
                        accountDivider
                        Button {
                            var transaction = Transaction()
                            transaction.disablesAnimations = true
                            withTransaction(transaction) { showingAppearance = true }
                        } label: {
                            AccountSettingLabel(title: copy("Appearance", "外观"), value: displayPreferences.snapshot.appearance.title(in: language), chevron: true)
                        }.accessibilityIdentifier("account.appearance")
                        accountDivider
                    }
                    Toggle(isOn: $photoWatermark) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(copy("Photo watermark", "照片水印")).font(.d1Fragment)
                            Text("Nexleap One").font(.d1Metadata).foregroundStyle(Color.d1TextSecondary)
                        }
                    }
                    .tint(Color.d1TextPrimary).frame(minHeight: 65)
                    .accessibilityIdentifier("account.photoWatermark")
                    .accessibilityHint(copy("Applies to photos shared or saved from this app. Originals stay unchanged.", "用于从 App 分享或保存的照片，原始素材不变。"))

                    accountDivider.padding(.top, 14)
                    NavigationLink { AccountPrivacyView(language: language) } label: {
                        AccountSettingLabel(title: copy("Privacy & Data", "隐私与数据"), chevron: true)
                    }.accessibilityIdentifier("account.privacy")
                    accountDivider
                    NavigationLink { AccountHelpView(language: language) } label: {
                        AccountSettingLabel(title: copy("Help & Feedback", "帮助与反馈"), chevron: true)
                    }.accessibilityIdentifier("account.help")

                    sectionTitle(copy("About", "关于"))
                    accountDivider
                    AccountSettingLabel(title: copy("App version", "应用版本"), value: appVersion)
                    NavigationLink {
                        AccountInformationView(title: copy("Licenses", "许可协议"),
                            text: copy("This internal build uses Apple system frameworks. Third-party notices must be verified against the release dependency list before distribution.",
                                       "此内部版本使用 Apple 系统框架。正式分发前，需要根据发布版本的依赖清单核验第三方许可声明。"))
                    } label: { AccountSettingLabel(title: copy("Licenses", "许可协议"), chevron: true) }
                    if identity != nil {
                        accountDivider.padding(.top, 16)
                        Button(copy("Log out of demo", "退出演示登录")) { showingLogout = true }
                            .font(.d1Action).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .foregroundStyle(Color.d1TextSecondary)
                            .accessibilityIdentifier("account.logout")
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, D1Spacing.screen).padding(.top, 16).padding(.bottom, 28)
        }
        .buttonStyle(.plain).scrollIndicators(.hidden)
        .d1ScreenBackground().accessibilityIdentifier(D1AccessibilityID.accountScreen)
        .onChange(of: showingAppearance) { _, visible in onAppearancePresentedChanged?(visible) }
        .accessibilityHidden(showingAppearance || showingLogout)
        .preference(key: D1ModalBackdropPreference.self, value: showingLogout)
        .sheet(isPresented: $showingLogout) {
            if let identity { NexleapLogoutSheet(controller: identity, language: language) }
        }
        .fullScreenCover(isPresented: $showingAppearance) {
            if let displayPreferences {
                AccountAppearanceView(store: displayPreferences) {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { showingAppearance = false }
                }
                .presentationBackground(.ultraThinMaterial)
                .preferredColorScheme(displayPreferences.snapshot.appearance.colorScheme)
            }
        }
    }

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if let version, let build { return "\(version) (\(build))" }
        return profile.appVersion
    }

    private var accountDivider: some View {
        Rectangle().fill(Color.d1BorderSubtle).frame(height: 0.5).accessibilityHidden(true)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.d1Metadata).foregroundStyle(Color.d1TextSecondary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 20).padding(.bottom, 8)
    }

    private var profileHero: some View {
        VStack(alignment: .leading, spacing: D1Spacing.content) {
            HStack(spacing: D1Spacing.small) {
                profileAvatar
                VStack(alignment: .leading, spacing: D1Spacing.micro) {
                    Text(localProfile?.displayName ?? (profileLoadFailed
                        ? copy("Profile unavailable", "无法读取资料") : copy("Loading profile…", "正在读取资料…")))
                        .font(.d1Settings).lineLimit(2).accessibilityIdentifier("account.profile.name")
                    Text(copy("Local test profile", "本机测试资料"))
                        .font(.d1Metadata).foregroundStyle(Color.d1TextSecondary)
                }
                Spacer(minLength: 0)
                Button(copy("Edit", "编辑")) { onEdit?() }
                    .font(.d1Action).d1MinimumTouchTarget().buttonStyle(.plain)
                    .disabled(onEdit == nil).accessibilityIdentifier("account.profile.edit")
            }
            .frame(minHeight: 64)
            if profileLoadFailed {
                Text(copy("Couldn’t load profile. Your saved profile has not been changed.",
                          "无法读取资料。已保存的资料未被更改。"))
                    .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                Button(copy("Try Again", "重试")) { onRetryProfile?() }
                    .buttonStyle(D1NoteActionStyle()).accessibilityIdentifier("account.profile.retry")
            }
            accountDivider
            VStack(alignment: .leading, spacing: 8) {
                Text(copy("WHAT MATTERS TO ME", "我在意的事")).font(.d1Metadata).tracking(0.5)
                Text(copy("Choose the interests I want to remember.", "选择我想记住的兴趣。"))
                    .font(.d1Caption)
            }.foregroundStyle(Color.d1TextSecondary)
            NavigationLink {
                AccountMemoryPreferencesView(language: language, fileURL: displayPreferences?.accountPreferencesURL)
            } label: {
                Text(copy("Choose interests", "选择兴趣"))
                    .font(.d1Action).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.plain).accessibilityIdentifier("account.preferences")
        }
        .padding(D1Spacing.content)
        .background(Color.d1BackgroundElevated, in: RoundedRectangle(cornerRadius: D1Radius.sheet))
    }

    private var profileAvatar: some View {
        LocalProfileAvatarView(displayName: localProfile?.displayName ?? profile.avatarInitial,
                               jpegData: localProfile?.avatarJPEG, size: 56)
            .contentShape(Circle()).onTapGesture { onEdit?() }
            .onLongPressGesture(minimumDuration: 1.2) { onProfileHold?() }
            .accessibilityLabel(copy("Edit profile avatar", "编辑头像"))
            .accessibilityAddTraits(.isButton).accessibilityAction { onEdit?() }
            .accessibilityIdentifier(D1AccessibilityID.accountAvatar)
    }
}

struct AccountSettingLabel: View {
    let title: String
    var value: String? = nil
    var chevron = false

    var body: some View {
        HStack(spacing: D1Spacing.content) {
            Text(title).font(.d1Fragment).foregroundStyle(Color.d1TextPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let value {
                Text(value).font(.d1Metadata).foregroundStyle(Color.d1TextSecondary)
                    .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
            }
            if chevron {
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .regular))
                    .foregroundStyle(Color.d1TextSecondary).frame(width: 18)
            }
        }
        .frame(minHeight: 52).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .listRowBackground(Color.clear).listRowSeparator(.hidden)
    }
}

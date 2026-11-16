import SwiftUI

struct AccountMemoryPreferencesView: View {
    let language: D1AppLanguage
    @State private var store: LocalMemoryPreferencesStore
    @State private var selectedIDs: Set<String>
    @State private var query = ""
    @State private var editing: LocalMemoryPreference?
    @State private var confirmDiscard = false
    @Environment(\.dismiss) private var dismiss
    @FocusState private var searchFocused: Bool

    init(language: D1AppLanguage, fileURL: URL?) {
        self.language = language
        let store = LocalMemoryPreferencesStore(fileURL: fileURL)
        _store = State(initialValue: store)
        _selectedIDs = State(initialValue: store.selectedInterestIDs)
    }
    private func copy(_ en: String, _ zh: String) -> String { language.text(en, zh) }
    private var filtered: [NexleapInterest] { NexleapInterest.catalog.filter { $0.matches(query) } }
    private var dirty: Bool { selectedIDs != store.selectedInterestIDs }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(copy("What matters to me", "我在意的事")).font(.d1SectionTitle).padding(.top, 12)
                Text(copy("Choose the interests I want to remember.", "选择我想记住的兴趣。"))
                    .font(.d1Body)
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 18)).accessibilityHidden(true)
                    TextField(copy("Find an interest", "查找兴趣"), text: $query)
                        .font(.d1Body).focused($searchFocused).submitLabel(.search)
                        .onSubmit { searchFocused = false }
                        .accessibilityIdentifier("account.interests.search")
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.d1TextSecondary).d1MinimumTouchTarget() }
                            .accessibilityLabel(copy("Clear search", "清除搜索"))
                    }
                }
                .padding(.horizontal, 12).frame(minHeight: 48)
                .background(Color.d1BackgroundSubtle, in: RoundedRectangle(cornerRadius: D1Radius.media))

                NexleapInterestFlow {
                    ForEach(filtered) { interest in
                        let selected = selectedIDs.contains(interest.id)
                        Button {
                            if selected { selectedIDs.remove(interest.id) } else { selectedIDs.insert(interest.id) }
                        } label: {
                            HStack(spacing: 6) {
                                if selected { Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)) }
                                Text(interest.title(in: language)).font(.d1Action).fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .foregroundStyle(selected ? Color.d1ButtonInk : Color.d1TextPrimary)
                            .background(selected ? Color.d1TextPrimary : Color.d1BackgroundSubtle, in: Capsule())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("account.interest.\(interest.id)")
                    }
                }
                if filtered.isEmpty && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(copy("No matching interest yet.", "还没有找到这个兴趣。"))
                            .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                        Button {
                            searchFocused = false
                            editing = LocalMemoryPreference(id: UUID(), title: query.trimmingCharacters(in: .whitespacesAndNewlines), statement: "")
                        } label: {
                            Label(copy("Add my own preference", "补充我的偏好"), systemImage: "plus")
                                .font(.d1Action).frame(minHeight: 44)
                        }.accessibilityIdentifier("account.preference.add")
                    }
                }
                NavigationLink { SavedMemoryPreferencesView(language: language, store: store) } label: {
                    AccountSettingLabel(title: copy("Saved preferences", "已保存的偏好"), value: copy("\(store.items.count) notes", "\(store.items.count) 条"), chevron: true)
                }.padding(.top, 12).accessibilityIdentifier("account.preferences.savedEntry")
                Text(copy("Search if an interest isn’t listed here.", "如果这里没有想选的兴趣，可以搜索查找。"))
                    .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                if store.failed {
                    Text(copy("Couldn’t read or save preferences. Previous choices have not been replaced.", "无法读取或保存偏好，原有选择未被覆盖。"))
                        .font(.d1Caption).foregroundStyle(Color.d1TextSecondary).accessibilityIdentifier("account.preferences.error")
                    Button(copy("Try Again", "重试")) { if store.reload() { selectedIDs = store.selectedInterestIDs } }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively).buttonStyle(.plain)
        .d1ScreenBackground().navigationTitle(copy("Memory Preferences", "记忆偏好"))
        .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
        .navigationBarBackButtonHidden(dirty)
        .toolbar {
            if dirty {
                ToolbarItem(placement: .topBarLeading) {
                    Button { searchFocused = false; confirmDiscard = true } label: { Image(systemName: "chevron.left").d1MinimumTouchTarget() }
                        .accessibilityLabel(copy("Back", "返回"))
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                searchFocused = false
                if store.saveInterests(selectedIDs) { dismiss() }
            } label: {
                Text(copy("Save", "保存")).font(.d1Action).frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.plain).foregroundStyle(Color.d1ButtonInk)
            .background(Color.d1TextPrimary, in: RoundedRectangle(cornerRadius: D1Radius.media))
            .disabled(!dirty).opacity(dirty ? 1 : 0.45)
            .padding(.horizontal, 20).padding(.vertical, 12).background(Color.d1BackgroundBase)
            .accessibilityIdentifier("account.interests.save")
        }
        .preference(key: D1HidesTabBarPreference.self, value: true)
        .preference(key: D1ModalBackdropPreference.self, value: editing != nil)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("account.preferences.screen")
        .sheet(item: $editing) { preference in
            AccountPreferenceEditor(original: preference, language: language) { store.upsert($0) }
        }
        .confirmationDialog(copy("Discard unsaved changes?", "放弃未保存的修改？"), isPresented: $confirmDiscard) {
            Button(copy("Discard Changes", "放弃修改"), role: .destructive) { dismiss() }
            Button(copy("Keep Editing", "继续编辑"), role: .cancel) { }
        }
    }
}

private struct SavedMemoryPreferencesView: View {
    let language: D1AppLanguage
    var store: LocalMemoryPreferencesStore
    @State private var editing: LocalMemoryPreference?
    @State private var deleting: LocalMemoryPreference?

    private func copy(_ en: String, _ zh: String) -> String { language.text(en, zh) }
    var body: some View {
        List {
            Text(copy("My saved notes. These are saved on this phone only.",
                      "我的偏好补充，仅保存在当前手机。"))
                .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            if store.items.isEmpty && !store.failed {
                Text(copy("No saved notes yet. Search for an interest to add one that isn’t listed.", "还没有补充偏好。可先搜索兴趣，找不到时再添加。"))
                    .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            ForEach(store.items) { item in
                VStack(alignment: .leading, spacing: 8) {
                    Text(item.title).font(.d1Body)
                    Text(item.statement).font(.d1Action).foregroundStyle(Color.d1TextSecondary)
                    HStack(spacing: 18) {
                        Button(copy("Edit", "编辑")) { editing = item }
                            .accessibilityIdentifier("account.preference.edit.\(item.id)")
                        Button(copy("Delete", "删除")) { deleting = item }
                            .accessibilityIdentifier("account.preference.delete.\(item.id)")
                    }
                    .buttonStyle(.borderless).font(.d1Metadata)
                    .frame(minHeight: 44)
                }
                .padding(.vertical, 10)
                .listRowBackground(Color.d1BackgroundElevated)
                .listRowSeparator(.hidden)
            }

            if store.failed {
                Text(copy("Couldn’t save or read preferences. Your saved preferences have not been replaced.",
                          "无法保存或读取偏好，原有偏好未被覆盖。"))
                    .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                    .accessibilityIdentifier("account.preferences.error")
                Button(copy("Try Again", "重试")) { store.reload() }
            }
        }
        .listStyle(.insetGrouped).scrollContentBackground(.hidden)
        .navigationTitle(copy("Saved preferences", "已保存的偏好"))
        .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
        .d1ScreenBackground().preference(key: D1HidesTabBarPreference.self, value: true)
        .accessibilityIdentifier("account.preferences.saved")
        .preference(key: D1ModalBackdropPreference.self, value: editing != nil)
        .sheet(item: $editing) { preference in
            AccountPreferenceEditor(original: preference, language: language) { saved in
                store.upsert(saved)
            }
        }
        .confirmationDialog(copy("Delete this preference?", "删除这条偏好？"),
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button(copy("Delete Preference", "删除偏好"), role: .destructive) {
                if let deleting { store.delete(id: deleting.id) }
                deleting = nil
            }
            Button(copy("Cancel", "取消"), role: .cancel) { deleting = nil }
        } message: {
            Text(copy("Only this phone’s preference is removed. Existing memories and original media are unchanged.",
                      "仅删除本机的这条偏好，不改变已有记忆或原始素材。"))
        }
    }
}

private struct AccountPreferenceEditor: View {
    let original: LocalMemoryPreference
    let language: D1AppLanguage
    let onSave: (LocalMemoryPreference) -> Bool
    @State private var title: String
    @State private var statement: String
    @State private var confirmDiscard = false
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var detent: PresentationDetent = .medium
    private enum Field: Hashable { case title, statement }
    @FocusState private var focus: Field?

    init(original: LocalMemoryPreference, language: D1AppLanguage,
         onSave: @escaping (LocalMemoryPreference) -> Bool) {
        self.original = original
        self.language = language
        self.onSave = onSave
        _title = State(initialValue: original.title)
        _statement = State(initialValue: original.statement)
    }

    private var dirty: Bool { title != original.title || statement != original.statement }
    private var valid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !statement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Capsule().fill(Color.d1BorderSubtle).frame(width: 36, height: 4)
                .frame(maxWidth: .infinity).padding(.top, 12).padding(.bottom, 14)
                .accessibilityHidden(true)
            Text(language.text("Memory Preference", "记忆偏好"))
                .font(.d1BodyEmphasis).foregroundStyle(Color.d1TextPrimary)
                .padding(.horizontal, D1Spacing.screen).padding(.bottom, 16)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(language.text("Title", "标题"))
                        .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                    TextField(language.text("What matters to me?", "我在意什么？"), text: $title)
                        .font(.d1Body).focused($focus, equals: .title)
                        .submitLabel(.next).onSubmit { focus = .statement }
                        .padding(12).frame(minHeight: 48)
                        .background(Color.d1BackgroundBase, in: RoundedRectangle(cornerRadius: D1Radius.media))
                        .accessibilityIdentifier("account.preference.title")
                    Text(language.text("My preference", "我的偏好"))
                        .font(.d1Caption).foregroundStyle(Color.d1TextSecondary).padding(.top, 8)
                    TextEditor(text: $statement)
                        .font(.d1Body).scrollContentBackground(.hidden)
                        .focused($focus, equals: .statement)
                        .frame(height: dynamicTypeSize.isAccessibilitySize ? 150 : 94)
                        .padding(8)
                        .background(Color.d1BackgroundBase, in: RoundedRectangle(cornerRadius: D1Radius.media))
                        .accessibilityLabel(language.text("My preference", "我的偏好"))
                        .accessibilityIdentifier("account.preference.statement")
                    Text(language.text("Saved on this phone only. This does not start processing or change existing memories.",
                                       "仅保存在本机，不会启动处理或改变已有记忆。"))
                        .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                    if failed {
                        Text(language.text("Couldn’t save. Your edits are still here; please try again.",
                                           "保存失败，编辑内容仍保留在此处，请重试。"))
                            .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                            .accessibilityIdentifier("account.preference.saveError")
                    }
                }
                .padding(.horizontal, D1Spacing.screen).padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively).scrollIndicators(.hidden)
            HStack(spacing: 12) {
                Spacer(minLength: 0)
                Button(language.text("Cancel", "取消"), action: requestCancel)
                    .buttonStyle(D1NoteActionStyle()).accessibilityIdentifier("account.preference.cancel")
                Button(language.text("Save", "保存")) {
                    focus = nil
                    if onSave(LocalMemoryPreference(id: original.id, title: title, statement: statement)) { dismiss() }
                    else { failed = true }
                }
                .buttonStyle(D1NoteActionStyle(primary: true))
                .disabled(!valid || !dirty).accessibilityIdentifier("account.preference.save")
            }
            .padding(.horizontal, D1Spacing.screen).padding(.top, 10).padding(.bottom, 16)
        }
        .foregroundStyle(Color.d1TextPrimary).background(Color.d1BackgroundElevated)
        .presentationBackground(Color.d1BackgroundElevated)
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large], selection: $detent)
        .presentationCornerRadius(D1Radius.sheet).presentationDragIndicator(.hidden)
        .interactiveDismissDisabled(dirty)
        .background(SheetDismissAttemptObserver(blocked: dirty, onAttempt: requestCancel))
        .onAppear { if dynamicTypeSize.isAccessibilitySize { detent = .large } }
        .onChange(of: dynamicTypeSize) { _, value in if value.isAccessibilitySize { detent = .large } }
        .onChange(of: focus) { _, field in
            if field != nil { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { detent = .large } }
        }
        .confirmationDialog(language.text("Discard unsaved changes?", "放弃未保存的修改？"), isPresented: $confirmDiscard) {
            Button(language.text("Discard Changes", "放弃修改"), role: .destructive) { dismiss() }
            Button(language.text("Keep Editing", "继续编辑"), role: .cancel) { }
        }
    }

    private func requestCancel() {
        focus = nil
        if dirty { confirmDiscard = true } else { dismiss() }
    }
}

struct AccountNotificationsView: View {
    let language: D1AppLanguage
    @State private var store: LocalNotificationPreferencesStore

    init(language: D1AppLanguage, fileURL: URL?) {
        self.language = language
        _store = State(initialValue: LocalNotificationPreferencesStore(fileURL: fileURL))
    }

    var body: some View {
        // Read the snapshot during body evaluation so Observation invalidates
        // this view after an atomic save (the binding setter is persistence-first).
        let preferences = store.snapshot
        Form {
            Section {
                D1SettingsIntroduction(text: language.text(
                    "Choose the updates that matter to you.", "选择你关心的提醒。"))
            }
            Section {
                Toggle(isOn: Binding(get: { preferences.memoriesReady }, set: { store.setMemoriesReady($0) })) {
                    D1SettingsLabel(title: language.text("Memories Ready", "记忆已就绪"),
                        subtitle: language.text("When a new memory is ready to view.", "新的记忆生成完成、可以查看时。"))
                }
                .accessibilityIdentifier("account.notifications.memoriesReady")
                Toggle(isOn: Binding(get: { preferences.importantDeviceAlerts }, set: { store.setImportantDeviceAlerts($0) })) {
                    D1SettingsLabel(title: language.text("Important Device Alerts", "重要设备提醒"),
                        subtitle: language.text("Storage almost full or a critical device error.", "设备存储即将用尽，或发生严重设备错误时。"))
                }
                .accessibilityIdentifier("account.notifications.deviceAlerts")
            } footer: {
                Text(language.text("Choices are saved on this phone only. Notification delivery is not connected; no system permission is requested.",
                                   "选项仅保存在本机。通知服务尚未接入，不会申请系统权限或发送通知。"))
                    .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                    .accessibilityIdentifier("account.notifications.localOnly")
            }
            .tint(Color.d1AccentFill)
            .listRowBackground(Color.d1BackgroundElevated)
            .listRowSeparator(.hidden)
            Section {
                D1SettingsIntroduction(text: language.text(
                    "Low battery is handled primarily by Nexleap One hardware feedback in V1 and is not a default phone push notification.",
                    "V1 的低电量主要通过 Nexleap One 硬件反馈提醒，默认不向手机推送。"))
            }
            if let failure = store.failure {
                Section {
                    Text(failure == .read
                         ? language.text("Couldn’t read notification choices. Saved choices have not been changed.", "无法读取通知选项，原有选项未被更改。")
                         : language.text("Couldn’t save this change. Your previous choice is still in use.", "无法保存此次修改，仍使用之前的选项。"))
                        .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                        .accessibilityIdentifier("account.notifications.error")
                    Button(language.text("Try Again", "重试")) { store.reload() }
                }
                .listRowBackground(Color.d1BackgroundElevated)
            }
        }
        .d1SettingsSurface(title: Text(verbatim: language.text("Notifications", "通知")))
        .accessibilityIdentifier("account.notifications.screen")
    }
}

struct AccountPrivacyView: View {
    let language: D1AppLanguage
    private func copy(_ en: String, _ zh: String) -> String { language.text(en, zh) }
    var body: some View {
        Form {
            Section {
                D1SettingsIntroduction(text: copy("Manage what stays on this phone and learn how your data is used.",
                                                "了解本机保存的数据，以及这些数据如何被使用。"))
            }
            Section(copy("MY DATA", "我的数据")) {
                information("My memories & captures", "我的记忆与素材",
                            "The import tool shows the local test-media count and the result of your import. Importing a file does not mean it is published to Memory or that a new memory has been generated. It is not authorization to upload the file.",
                            "导入工具可查看本机测试素材数量与本次导入结果。导入文件不代表已发布到 Memory 页面，也不代表已生成新的记忆，更不等于授权上传。")
                information("Memory Profile & Stories", "记忆偏好与补记",
                            "Nickname, avatar, preferences and My story edits remain local in this build. Changing the app language does not translate these texts.",
                            "此版本的昵称、头像、偏好和补记保存在本机。切换应用语言不会翻译这些文字。")
                information("Export My Data", "导出我的数据",
                            "A complete data-export package is not connected yet. No export file is created by opening this page. Media sharing and a full account-data export are different operations.",
                            "完整数据包导出尚未接入。打开此页面不会创建导出文件；素材分享和完整账户数据导出是不同的操作。")
            }
            .listRowBackground(Color.d1BackgroundElevated)
            .listRowSeparator(.hidden)
            Section(copy("ACCOUNT & DATA", "账户与数据")) {
                information("Delete Account & Data", "删除账户与数据",
                            "This is a local test profile, not a signed-in cloud account. Account deletion is not connected. Deleting an original must separately confirm removal of only the App copy; it must not delete Photos, device or cloud copies.",
                            "当前是本机测试资料，并非已登录的云端账户，尚未接入账户注销。删除原件必须单独确认，仅针对 App 内副本，不得删除手机相册、设备或云端副本。")
            }
            .listRowBackground(Color.d1BackgroundElevated)
            .listRowSeparator(.hidden)
            Section(copy("POLICIES", "政策说明")) {
                information("Privacy Policy", "隐私政策",
                            "The release privacy policy is not published in this build. Current boundary: access only media you explicitly select; do not attach media or added stories to feedback automatically.",
                            "此版本尚未发布正式隐私政策。当前边界：只访问你主动选择的素材；不向反馈自动附加素材或补记。")
                information("Terms", "使用条款", "Release terms require a verified document before publication. This screen does not record acceptance of any terms.",
                            "正式使用条款需在发布前核验。此页面不会记录你接受了任何条款。")
            }
            .listRowBackground(Color.d1BackgroundElevated)
            .listRowSeparator(.hidden)
        }
        .d1SettingsSurface(title: Text(verbatim: copy("Privacy & Data", "隐私与数据")))
        .accessibilityIdentifier("account.privacy.screen")
    }
    private func information(_ en: String, _ zh: String, _ textEN: String, _ textZH: String) -> some View {
        NavigationLink {
            AccountInformationView(title: copy(en, zh), text: copy(textEN, textZH))
        } label: { D1SettingsLabel(title: copy(en, zh)) }
    }
}

struct AccountInformationView: View {
    let title: String
    let text: String
    var body: some View {
        Form {
            Section {
                Text(verbatim: text).font(.d1Body).foregroundStyle(Color.d1TextSecondary)
                    .lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, D1Spacing.compact)
            }
            .listRowBackground(Color.d1BackgroundElevated)
            .listRowSeparator(.hidden)
        }
        .d1SettingsSurface(title: Text(verbatim: title))
        .accessibilityIdentifier("account.information.screen")
    }
}

struct AccountHelpView: View {
    let language: D1AppLanguage
    @State private var query = ""
    @State private var showingBasics = false
    private func copy(_ en: String, _ zh: String) -> String { language.text(en, zh) }
    private var articles: [(String, String)] {
        [
            (copy("Pairing & Connection", "配对与连接"), copy("The Device page can demonstrate connection states in this build. Production must use device acknowledgements, never a screen tap. A local test import does not connect Nexleap One.", "本演示可切换 Device 的连接状态。量产版必须使用设备确认，不得靠点击状态完成连接。测试导入不会连接 Nexleap One。")),
            (copy("Sync", "同步"), copy("Hardware sync requires an acknowledged connection. Import media (test) is a separate local input, not a hardware sync.", "硬件同步需要设备确认连接。测试导入是独立的本机素材入口，并非硬件同步。")),
            (copy("Capture & Camera", "拍摄与相机"), copy("Automatic capture produces video. Manual originals and selected memory clips are different items and must keep their source identity.", "无感拍摄产出视频。手动原件与入选记忆的片段是不同对象，需保留各自来源。")),
            (copy("Memories & Processing", "记忆与处理"), copy("A day is summarized once. Local preview validates interactions, not model quality. Import does not automatically authorize a cloud call.", "同一天只进行一次总结式生成。本地预览验证交互，不代表模型质量；导入不会自动授权云端调用。")),
            (copy("Battery & Storage", "电量与存储"), copy("Demo battery and storage values are examples only. Production must show verified readings from connected hardware; importing phone media cannot determine those readings.", "演示电量和存储仅是示例。量产版必须显示已连接设备的真实读数，不能根据手机导入素材推测。"))
        ]
    }
    private var matchingArticles: [(String, String)] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return articles.filter {
            search.isEmpty || $0.0.localizedCaseInsensitiveContains(search) || $0.1.localizedCaseInsensitiveContains(search)
        }
    }
    var body: some View {
        Form {
            Section {
                D1SettingsIntroduction(text: copy("Answers about capture, syncing, and your memories.",
                                                "了解拍摄、同步和记忆的使用方式。"))
            }
            Section(copy("HELP ARTICLES", "帮助文章")) {
                if matchingArticles.isEmpty {
                    D1SettingsLabel(title: copy("No matching articles", "没有找到相关文章"),
                                    subtitle: copy("Try another word, or contact support below.", "试试其他词语，或查看下方的支持选项。"))
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("account.help.noResults")
                    Button(copy("Clear search", "清除搜索")) { query = "" }
                        .accessibilityIdentifier("account.help.clearSearch")
                } else {
                    ForEach(matchingArticles, id: \.0) { article in
                        NavigationLink {
                            AccountInformationView(title: article.0, text: article.1)
                        } label: { D1SettingsLabel(title: article.0) }
                    }
                }
            }
            .listRowBackground(Color.d1BackgroundElevated)
            .listRowSeparator(.hidden)
            Section(copy("SUPPORT", "支持")) {
                NavigationLink {
                    AccountFeedbackDraftView(language: language)
                } label: { D1SettingsLabel(title: copy("Report a Problem", "报告问题")) }
                .accessibilityIdentifier("account.help.report")
                NavigationLink {
                    AccountFeedbackDraftView(language: language)
                } label: { D1SettingsLabel(title: copy("Send Feedback", "提供反馈")) }
                .accessibilityIdentifier("account.help.feedback")
                Button { showingBasics = true } label: { D1SettingsLabel(title: copy("Device Basics", "设备基础")) }
                    .accessibilityIdentifier("account.help.basics")
                NavigationLink {
                    AccountInformationView(title: copy("Contact Support", "联系支持"),
                        text: copy("A verified support address is not configured in this internal build. You can share a written feedback draft with the product team using the system share sheet; nothing is submitted automatically.",
                                   "此内部版本尚未配置经核验的支持地址。你可以通过系统分享面板把书面反馈交给产品团队；不会自动提交任何内容。"))
                } label: { D1SettingsLabel(title: copy("Contact Support", "联系支持")) }
                .accessibilityIdentifier("account.help.contact")
            }
            .listRowBackground(Color.d1BackgroundElevated)
            .listRowSeparator(.hidden)
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: copy("Search help articles", "搜索帮助文章"))
        .d1SettingsSurface(title: Text(verbatim: copy("Help & Feedback", "帮助与反馈")))
        .accessibilityIdentifier("account.help.screen")
        .sheet(isPresented: $showingBasics) { NexleapBasicsView(language: language) { showingBasics = false } }
    }
}

struct AccountFeedbackDraftView: View {
    let language: D1AppLanguage
    @State private var text = ""
    @State private var includeVersion = false
    @State private var confirmingDiscard = false
    @Environment(\.dismiss) private var dismiss
    private var shareText: String {
        guard includeVersion else { return text }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        return text + "\n\nNexleap " + version + "\niOS " + UIDevice.current.systemVersion
    }
    var body: some View {
        Form {
            Section(language.text("My feedback", "我的反馈")) {
                TextEditor(text: $text).frame(minHeight: 180)
                    .accessibilityLabel(language.text("My feedback", "我的反馈"))
                    .accessibilityIdentifier("account.feedback.text")
            }
            .listRowBackground(Color.d1BackgroundElevated)
            .listRowSeparator(.hidden)
            Section {
                Toggle(language.text("Include app and iOS version", "附加应用和 iOS 版本"), isOn: $includeVersion)
                Text(language.text("No photos, videos, stories, device ID or logs are attached. This is a draft; use Share to choose a recipient. Nothing is submitted automatically.",
                                   "不附加照片、视频、补记、设备 ID 或日志。这是一份草稿；点击分享后自行选择接收方，不会自动提交。"))
                    .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
            }
            .listRowBackground(Color.d1BackgroundElevated)
            .listRowSeparator(.hidden)
            Section {
                ShareLink(item: shareText) {
                    Text(language.text("Share feedback draft", "分享反馈草稿"))
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("account.feedback.share")
            }
            .listRowBackground(Color.d1BackgroundElevated)
        }
        .d1SettingsSurface(title: Text(verbatim: language.text("Feedback draft", "反馈草稿")))
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    if text.isEmpty { dismiss() } else { confirmingDiscard = true }
                } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel(language.text("Back", "返回")).accessibilityIdentifier("account.feedback.back")
            }
        }
        .confirmationDialog(language.text("Discard this feedback draft?", "放弃这份反馈草稿？"), isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button(language.text("Discard Changes", "放弃修改"), role: .destructive) { dismiss() }
                .accessibilityIdentifier("feedback.discard")
            Button(language.text("Keep Editing", "继续编辑"), role: .cancel) {}
        } message: {
            Text(language.text("Your text has not been submitted or saved. Sharing does not save the draft in Nexleap.",
                               "文字尚未提交或保存。通过系统分享也不会在 Nexleap 内保存草稿。"))
        }
        .accessibilityIdentifier("account.feedback.screen")
    }
}

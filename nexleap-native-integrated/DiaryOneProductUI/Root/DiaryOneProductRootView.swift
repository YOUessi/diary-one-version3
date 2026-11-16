import SwiftUI

struct DiaryOneProductUIConfiguration {
    let dependencies: ProductDependencies
    let initialTab: ProductTab
    let onProfileHold: (() -> Void)?
    let onImportMedia: (() -> Void)?
    let displayPreferences: LocalDisplayPreferencesStore?
    let dataRefreshToken: Int
    let localImportStatus: LifeImportStatus?
    var demoLibrary: DemoLibrarySession? = nil
    var onToggleDemo: (() -> Void)? = nil
    var identity: NexleapIdentityController? = nil

    init(
        dependencies: ProductDependencies,
        initialTab: ProductTab,
        onProfileHold: (() -> Void)?,
        dataRefreshToken: Int = 0,
        onImportMedia: (() -> Void)? = nil,
        displayPreferences: LocalDisplayPreferencesStore? = nil,
        localImportStatus: LifeImportStatus? = nil
    ) {
        self.dependencies = dependencies
        self.initialTab = initialTab
        self.onProfileHold = onProfileHold
        self.onImportMedia = onImportMedia
        self.displayPreferences = displayPreferences
        self.dataRefreshToken = dataRefreshToken
        self.localImportStatus = localImportStatus
    }

    static var consumerBuild1: DiaryOneProductUIConfiguration {
        DiaryOneProductUIConfiguration(
            dependencies: .build1,
            initialTab: .diary,
            onProfileHold: nil
        )
    }
}

struct DiaryOneProductRootView: View {
    let configuration: DiaryOneProductUIConfiguration
    @State private var showsSplash = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Group {
                if let identity = configuration.identity, identity.phase != .ready {
                    NexleapEntryView(controller: identity, language: configuration.displayPreferences?.snapshot.language ?? .english)
                } else {
                    DiaryOneProductSessionView(configuration: configuration)
                        .id(configuration.dependencies.searchScopeID + (configuration.identity?.session?.id ?? ""))
                }
            }

            if showsSplash {
                NexleapLaunchSplash()
                    .contentShape(Rectangle())
                    .onTapGesture { /* The launch cover consumes taps until it fades. */ }
                    .transition(.opacity)
                    .zIndex(100)
            }
        }
        .environment(\.nexleapIdentity, configuration.identity)
        .preferredColorScheme(configuration.displayPreferences?.snapshot.appearance.colorScheme)
        .task { await configuration.identity?.restore() }
        .task {
            guard showsSplash else { return }
            do {
                try await Task.sleep(for: .milliseconds(NexleapLaunchTiming.holdMilliseconds))
                try Task.checkCancellation()
                withAnimation(.easeOut(duration: reduceMotion ? 0.1 : NexleapLaunchTiming.fadeSeconds)) {
                    showsSplash = false
                }
            } catch { /* A removed root must not reveal a different session. */ }
        }
    }
}



enum MemoryRoute: Hashable {
    case search, chapter(MemoryReference), captured([CapturedItemVM])
    case lifestyle(LifestyleSeriesVM), lifestyles([LifestyleSeriesVM])
}

private struct DiaryOneProductSessionView: View {
    let configuration: DiaryOneProductUIConfiguration

    @State private var selectedTab: ProductTab
    @State private var memorySearchRequestToken = 0
    @State private var searchOrigin: ProductTab = .memory
    @State private var diaryPath: [MemoryReference] = []
    @State private var diaryStore: DiaryPresentationStore
    @State private var memoryPath: [MemoryRoute] = []
    @State private var searchStore: MemorySearchPresentationStore
    @State private var profileStore: LocalProfilePresentationStore
    @State private var editingProfile = false
    @State private var profileEditor: LocalProfileEditorModel?
    @State private var deviceDetailHidesTabBar = false
    @State private var memoryDetailHidesTabBar = false
    @State private var accountDetailHidesTabBar = false
    @State private var accountAppearancePresented = false
    @State private var accountEditorPresented = false
    @State private var keyboardCoversBottom = false
    @State private var diaryCalendarPresented = false
    @State private var displayPreferences: LocalDisplayPreferencesStore
    @Environment(\.scenePhase) private var scenePhase

    init(configuration: DiaryOneProductUIConfiguration) {
        self.configuration = configuration
        _displayPreferences = State(initialValue: configuration.displayPreferences ??
            .live(storageNamespace: configuration.dependencies.searchScopeID))
        _selectedTab = State(initialValue: configuration.initialTab)
        _profileStore = State(initialValue: LocalProfilePresentationStore(store: configuration.dependencies.localProfileStore))
        _diaryStore = State(initialValue: DiaryPresentationStore(
            repository: configuration.dependencies.diaryRepository
        ))
        _searchStore = State(initialValue: MemorySearchPresentationStore(
            source: configuration.dependencies.searchSource,
            details: configuration.dependencies.detailRepository,
            service: configuration.dependencies.searchService
        ))
    }

    var body: some View {
        // Keep native navigation stacks in a bounded viewport above the floating tabs.
        VStack(spacing: 0) {
        TabView(selection: $selectedTab) {
            NavigationStack(path: $diaryPath) {
                DiaryHomeView(
                    store: diaryStore,
                    onSearch: openMemorySearch,
                    importStatus: configuration.localImportStatus,
                    onImportDetails: configuration.onImportMedia,
                    onCalendarPresentationChanged: { diaryCalendarPresented = $0 }
                )
                .toolbar(.hidden, for: .navigationBar, .tabBar, .bottomBar)
                .navigationDestination(for: MemoryReference.self) { reference in
                    MemoryDetailView(
                        reference: reference,
                        repository: configuration.dependencies.detailRepository,
                        noteStore: configuration.dependencies.userStoryStore,
                        onStoryChanged: searchStore.invalidateForSourceChange
                    )
                    .id(reference)
                }
            }
            .tag(ProductTab.diary)
            .tabItem { Label("Life", systemImage: "square.grid.2x2") }


            NavigationStack(path: $memoryPath) {
                MemoryHomeView(
                    capturedByYou: configuration.dependencies.memoryRepository.capturedByYou,
                    lifestyleSeries: configuration.dependencies.memoryRepository.lifestyleSeries,
                    onSearch: openMemorySearch,
                    onOpenChapter: { memoryPath.append(.chapter($0)) }
                )
                .toolbar(.hidden, for: .navigationBar, .tabBar, .bottomBar)
                .navigationDestination(for: MemoryRoute.self) { route in
                    switch route {
                    case .search:
                        MemorySearchView(store: searchStore, focusRequestToken: memorySearchRequestToken, onBack: closeMemorySearch) {
                            memoryPath.append(.chapter($0))
                        }
                    case .captured(let items):
                        NexleapCapturedGallery(items: items)
                    case .lifestyle(let series):
                        LifestyleSeriesDetailView(series: series) { memoryPath.append(.chapter($0)) }
                    case .lifestyles(let series):
                        LifestyleAtlasCollection(series: series) { memoryPath.append(.chapter($0)) }
                    case .chapter(let reference):
                        MemoryDetailView(reference: reference,
                            repository: configuration.dependencies.detailRepository,
                            noteStore: configuration.dependencies.userStoryStore,
                            onStoryChanged: searchStore.invalidateForSourceChange)
                            .id(reference)
                    }
                }
            }
            .onPreferenceChange(D1HidesTabBarPreference.self) { memoryDetailHidesTabBar = $0 }
            .tag(ProductTab.memory)
            .tabItem { Label("Memory", systemImage: "square.stack") }


            NavigationStack {
                DeviceDisconnectedView(status: configuration.dependencies.deviceGateway.status,
                                       onImportMedia: configuration.onImportMedia,
                                       onToggleDemo: configuration.onToggleDemo,
                                       demoIsActive: configuration.demoLibrary != nil)
                    .toolbar(.hidden, for: .navigationBar, .tabBar, .bottomBar)
            }
            .onPreferenceChange(D1HidesTabBarPreference.self) { deviceDetailHidesTabBar = $0 }
            .tag(ProductTab.device)
            .tabItem { Label("Device", systemImage: "link") }


            NavigationStack {
                AccountHomeView(
                    profile: configuration.dependencies.accountRepository.profile,
                    onProfileHold: configuration.onProfileHold,
                    localProfile: profileStore.snapshot,
                    profileLoadFailed: profileStore.loadFailed,
                    onEdit: profileStore.snapshot != nil && !profileStore.loadFailed ? openProfileEditor : nil,
                    onRetryProfile: { Task { await profileStore.load() } },
                    displayPreferences: displayPreferences,
                    onAppearancePresentedChanged: { accountAppearancePresented = $0 }
                )
                .toolbar(.hidden, for: .navigationBar, .tabBar, .bottomBar)
                .navigationDestination(isPresented: $editingProfile) {
                    if let profileEditor {
                        LocalProfileEditorView(model: profileEditor,
                            onSaved: profileStore.accept, onClose: { editingProfile = false })
                    }
                }
            }
            .tag(ProductTab.account)
            .tabItem { Label("Account", systemImage: "person.fill") }
            .onPreferenceChange(D1HidesTabBarPreference.self) { accountDetailHidesTabBar = $0 }
            .onPreferenceChange(D1ModalBackdropPreference.self) { accountEditorPresented = $0 }
            .d1BackdropBlur(active: accountEditorPresented)

        }
            if showsTabBar {
                AppTabBar(selection: $selectedTab)
                    .zIndex(20)
                    .padding(.horizontal, D1Spacing.screen)
                    .allowsHitTesting(!navigationIsCovered)
                    .accessibilityHidden(navigationIsCovered)
                    .d1BackdropBlur(active: selectedTab == .diary && diaryCalendarPresented)
            }
        }
        .background(D1KeyboardVisibilityObserver(coversBottom: $keyboardCoversBottom).frame(width: 0, height: 0))
        .tint(Color.d1TextPrimary)
        .preferredColorScheme(displayPreferences.snapshot.appearance.colorScheme)
        .environment(\.locale, displayPreferences.snapshot.language.locale)
        .environment(\.demoLibrary, configuration.demoLibrary)

        .task { await diaryStore.start() }
        .task { await profileStore.load() }
        .onChange(of: editingProfile) { _, editing in
            if !editing {
                profileEditor?.deactivate()
                profileEditor = nil
                Task { await profileStore.load() }
            }
        }
        .onChange(of: configuration.dataRefreshToken) { _, _ in
            searchStore.invalidateForSourceChange()
            Task { await diaryStore.refresh() }
            if !editingProfile { Task { await profileStore.load() } }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { searchStore.suspend(); return }
            Task { await searchStore.revalidate() }
            Task { await diaryStore.refresh() }
            if !editingProfile { Task { await profileStore.refreshOnActivation() } }
        }
    }

    private func openProfileEditor() {
        guard let snapshot = profileStore.snapshot, !profileStore.loadFailed else { return }
        profileEditor = LocalProfileEditorModel(snapshot: snapshot, store: configuration.dependencies.localProfileStore)
        editingProfile = true
    }

    private func openMemorySearch() {
        searchOrigin = selectedTab
        memorySearchRequestToken += 1
        memoryPath = [.search]
        selectedTab = .memory
    }

    private func closeMemorySearch() {
        memoryPath.removeAll()
        selectedTab = searchOrigin
    }

    private var showsTabBar: Bool {
        if keyboardCoversBottom { return false }
        if selectedTab == .device { return !deviceDetailHidesTabBar }
        if selectedTab == .account { return !editingProfile && !accountDetailHidesTabBar }
        if selectedTab == .diary { return diaryPath.isEmpty }
        if selectedTab == .memory {
            if memoryDetailHidesTabBar { return false }
            if let route = memoryPath.last { if case .search = route { return true }; return false }
        }
        return true
    }

    private var navigationIsCovered: Bool {
        (selectedTab == .diary && diaryCalendarPresented) ||
            (selectedTab == .account && accountAppearancePresented)
    }
}

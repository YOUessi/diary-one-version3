import SwiftUI

@main
@MainActor
struct DiaryOneInternalApp: App {
    @State private var model = DiaryOneAppModel.live(
        storageNamespace: "DiaryOneInternal",
        preferencesSuiteName: "com.nexleap.diaryone.internal.preferences"
    )
    @State private var cloudJobs = InternalCloudJobController(storageNamespace: "DiaryOneInternal")
    @State private var isInternalToolsPresented = false
    @State private var isMaterialImportPresented = false
    @State private var displayPreferences = LocalDisplayPreferencesStore.live(storageNamespace: "DiaryOneInternal")
    @AppStorage("NexleapDemo040.enabled") private var demoEnabled = true
    @State private var identity = NexleapIdentityController(
        gateway: DemoIdentityGateway(fileURL: DiaryOneStorageLocation.baseURL(storageNamespace: "NexleapDemo041").appendingPathComponent("session.json")),
        defaults: .standard)
    @State private var demoLibrary: DemoLibrarySession? = {
        guard !FrontendReviewBuild.allowsInternalCloudTools, let catalog = NexleapDemoCatalog.bundled else { return nil }
        return DemoLibrarySession(catalog: catalog, root: DiaryOneStorageLocation.baseURL(storageNamespace: "NexleapDemo040"))
    }()

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let sessionID = APP120DemoUITestHost.sessionID {
                APP120DemoUITestHost(sessionID: sessionID)
            } else if let sessionID = APP118ImportStatusUITestHost.sessionID {
                APP118ImportStatusUITestHost(sessionID: sessionID)
            } else if let sessionID = APP117DevicePreviewHost.sessionID {
                APP117DevicePreviewHost(sessionID: sessionID)
            } else if let sessionID = APP116ImportUITestHost.sessionID {
                APP116ImportUITestHost(sessionID: sessionID)
            } else if let sessionID = LocalProfileUITestHost.sessionID {
                LocalProfileUITestHost(sessionID: sessionID)
            } else if let sessionID = Build2BUITestHost.sessionID {
                Build2BUITestHost(sessionID: sessionID)
            } else {
                liveContent
            }
            #else
            liveContent
            #endif
        }
    }

    private var liveContent: some View {
            DiaryOneProductRootView(
                configuration: reviewConfiguration
            )
            .task { await model.start(); if FrontendReviewBuild.allowsInternalCloudTools { await cloudJobs.start() } }
            .onChange(of: cloudJobs.productRefreshRevision) { _, _ in Task { await model.reload() } }
            .sheet(isPresented: $isInternalToolsPresented) {
                InternalPipelineRootView(model: model, cloudJobs: cloudJobs)
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $isMaterialImportPresented) {
                InternalMaterialImportView(model: model, blocksLibraryChanges: cloudJobs.blocksLibraryChanges,
                    isChinese: displayPreferences.snapshot.language == .simplifiedChinese)
                    .preferredColorScheme(displayPreferences.snapshot.appearance.colorScheme)
                    .environment(\.locale, displayPreferences.snapshot.language.locale)
            }
    }

    private var reviewConfiguration: DiaryOneProductUIConfiguration {
        let real = ProductDependencies.archiveBacked(storageNamespace: "DiaryOneInternal")
        let activeDemo = demoEnabled ? demoLibrary : nil
        var result = DiaryOneProductUIConfiguration(
            dependencies: activeDemo?.dependencies(preserving: real) ?? real,
            initialTab: .diary, onProfileHold: FrontendReviewBuild.allowsInternalCloudTools ? { isInternalToolsPresented = true } : nil,
            dataRefreshToken: model.productDataRevision,
            onImportMedia: { demoEnabled = false; isMaterialImportPresented = true },
            displayPreferences: displayPreferences,
            localImportStatus: activeDemo != nil || FrontendReviewBuild.allowsInternalCloudTools ? nil :
                LifeImportStatus.resolve(progress: model.importProgress, outcome: model.lastImportOutcome, storedItemCount: model.rawAssets.count))
        result.demoLibrary = activeDemo
        if !FrontendReviewBuild.allowsInternalCloudTools { result.identity = identity }
        if demoLibrary != nil { result.onToggleDemo = { demoEnabled.toggle() } }
        return result
    }
}

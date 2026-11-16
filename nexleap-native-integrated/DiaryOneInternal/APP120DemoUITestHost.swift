#if DEBUG
import SwiftUI
struct APP120DemoUITestHost: View {
    static var sessionID: String? { ProcessInfo.processInfo.environment["APP120_DEMO_SESSION"].flatMap(UUID.init(uuidString:))?.uuidString }
    let sessionID: String
    @State private var library: DemoLibrarySession?
    @State private var preferences: LocalDisplayPreferencesStore
    @State private var identity: NexleapIdentityController
    init(sessionID: String) {
        self.sessionID = sessionID
        let name = "APP120DemoTest-" + sessionID
        _library = State(initialValue: NexleapDemoCatalog.bundled.map { DemoLibrarySession(catalog:$0,root:DiaryOneStorageLocation.baseURL(storageNamespace:name)) })
        let preferences = LocalDisplayPreferencesStore.live(storageNamespace:name)
        if ProcessInfo.processInfo.environment["APP120_LANGUAGE"] == "zh" { _ = preferences.selectLanguage(.simplifiedChinese) }
        if ProcessInfo.processInfo.environment["APP120_APPEARANCE"] == "dark" { _ = preferences.selectAppearance(.dark) }
        _preferences = State(initialValue:preferences)
        _identity = State(initialValue: NexleapIdentityController(
            gateway: DemoIdentityGateway(fileURL: DiaryOneStorageLocation.baseURL(storageNamespace:name).appendingPathComponent("identity.json")),
            defaults: UserDefaults(suiteName: name)!))
    }
    var body: some View {
        if let library {
            DiaryOneProductRootView(configuration:configuration(library))
        } else { Text("APP120 resources missing").accessibilityIdentifier("demo.resources.missing") }
    }
    private func configuration(_ library:DemoLibrarySession) -> DiaryOneProductUIConfiguration {
        let real = ProductDependencies.archiveBacked(storageNamespace:"APP120DemoTest-"+sessionID)
        var config = DiaryOneProductUIConfiguration(dependencies:library.dependencies(preserving:real),initialTab:.diary,onProfileHold:nil,displayPreferences:preferences)
        config.demoLibrary = library
        if ProcessInfo.processInfo.environment["APP121_IDENTITY"] == "1" { config.identity = identity }
        return config
    }
}
#endif

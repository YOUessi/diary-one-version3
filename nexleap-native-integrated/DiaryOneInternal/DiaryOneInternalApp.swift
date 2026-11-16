import SwiftUI

@main
@MainActor
struct DiaryOneInternalApp: App {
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

    private var liveContent: some View { V4IntegratedRoot() }
}

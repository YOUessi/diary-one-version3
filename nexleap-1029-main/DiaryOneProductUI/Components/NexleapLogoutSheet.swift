import SwiftUI

struct NexleapLogoutSheet: View {
    let controller: NexleapIdentityController
    let language: D1AppLanguage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Capsule().fill(Color.d1BorderSubtle).frame(width: 36, height: 4).frame(maxWidth: .infinity).accessibilityHidden(true)
                Text(language.text("Log out of demo?", "退出演示登录？")).font(.d1SectionTitle)
                Text(language.text("You’ll return to sign-in. Media, stories, stars and my local profile stay on this phone.",
                                   "退出后返回演示登录入口。本机素材、补记、收藏和我的资料都会保留。"))
                    .font(.d1Body).foregroundStyle(Color.d1TextSecondary).lineSpacing(4)
                if let failure = controller.failure {
                    Text(failure.message(language)).font(.d1Caption).accessibilityIdentifier("logout.error")
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { logoutButtons }
                    VStack(spacing: 12) { logoutButtons }
                }.disabled(controller.busy)
            }.padding(20)
        }.background(Color.d1BackgroundElevated)
            .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(310), .large])
            .presentationBackground(Color.d1BackgroundElevated)
            .presentationCornerRadius(D1Radius.sheet).presentationDragIndicator(.hidden)
            .interactiveDismissDisabled(controller.busy)
            .accessibilityIdentifier("logout.sheet")
    }
    @ViewBuilder private var logoutButtons: some View {
        Button(language.text("Stay here", "暂不退出")) { dismiss() }
            .buttonStyle(D1NoteActionStyle()).accessibilityIdentifier("logout.cancel")
        Button(language.text(controller.busy ? "Logging out…" : "Log out", controller.busy ? "正在退出…" : "退出")) {
            Task { await controller.signOut(); if controller.phase == .signedOut { dismiss() } }
        }.buttonStyle(D1NoteActionStyle(primary: true)).accessibilityIdentifier("logout.confirm")
    }
}

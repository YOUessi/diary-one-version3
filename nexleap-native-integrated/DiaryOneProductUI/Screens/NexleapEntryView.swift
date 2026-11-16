import SwiftUI

/// Nexleap-1029: confirmed sign-in and seven-step guide, backed by the isolated demo gateway.
struct NexleapEntryView: View {
    let controller: NexleapIdentityController
    let language: D1AppLanguage
    @State private var email = ""
    @State private var code = ""
    @State private var showBasics = false
    @State private var policy: String?
    @FocusState private var field: Field?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private enum Field { case email, code }
    private func copy(_ en: String, _ zh: String) -> String { language.text(en, zh) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: D1Spacing.section) {
                    NexleapWordmarkView(width: 132).padding(.top, 20)
                    if controller.mode == .demonstration {
                        Text(copy("FRONTEND DEMO", "前端演示"))
                            .font(.d1CaptionEmphasis).tracking(1).foregroundStyle(Color.d1TextSecondary)
                            .accessibilityIdentifier("auth.demo.notice")
                    }
                    switch controller.phase {
                    case .restoring:
                        Text(copy("Opening Nexleap…", "正在打开 Nexleap…")).font(.d1ChapterTitle)
                    case .signedOut: signIn
                    case .emailCode: emailCode
                    case .setup: setup
                    case .ready: EmptyView()
                    }
                    if let failure = controller.failure {
                        Text(failure.message(language)).font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                            .accessibilityIdentifier("auth.error")
                    }
                    if controller.busy {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(copy("Please wait…", "请稍候…")).font(.d1Caption)
                            Spacer()
                            Button(copy("Cancel", "取消")) { controller.cancelAuthentication() }
                                .buttonStyle(.plain).d1MinimumTouchTarget().accessibilityIdentifier("auth.cancel")
                        }
                    }
                }
                .padding(.horizontal, D1Spacing.screen).padding(.bottom, 32)
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately)
            .d1ScreenBackground().toolbar(.hidden, for: .navigationBar)
            .accessibilityIdentifier("auth.screen")
            .sheet(isPresented: $showBasics) {
                NexleapBasicsView(language: language) { showBasics = false }
            }
            .sheet(isPresented: Binding(get: { policy != nil }, set: { if !$0 { policy = nil } })) {
                NavigationStack {
                    AccountInformationView(title: policy ?? "", text: copy(
                        "This is a local frontend demonstration. No account is created, no code is sent and no terms acceptance is recorded. A verified privacy policy and terms must be connected before real sign-in is enabled.",
                        "当前为本机前端演示，不创建账号、不发送验证码、不记录条款同意。真实登录启用前，必须接入经核验的隐私政策与使用条款。"))
                        .toolbar { ToolbarItem(placement: .cancellationAction) {
                            Button { policy = nil } label: { Image(systemName: "xmark") }
                                .accessibilityLabel(copy("Close", "关闭"))
                        } }
                }.presentationDetents([.medium, .large])
            }
        }.tint(Color.d1TextPrimary)
    }

    private var signIn: some View {
        VStack(alignment: .leading, spacing: 16) {
            entryHeading(copy("Sign in to Nexleap", "登录 Nexleap"))
            Text(copy("Keep the moments that make life yours.", "把生活里值得留住的片刻，慢慢收好。"))
                .font(.d1Body).foregroundStyle(Color.d1TextSecondary).lineSpacing(4)
            if controller.mode == .demonstration {
                Text(copy("Try the sign-in flow without creating an account. Nothing is sent to Apple, Google or your email.",
                          "体验登录流程，不会创建真实账号，也不会向 Apple、Google 或邮箱发送请求。"))
                    .font(.d1Caption).foregroundStyle(Color.d1TextSecondary).padding(.bottom, 8)
            }
            action(copy("Continue with Apple", "使用 Apple 继续"), id: "auth.apple") {
                field = nil; Task { await controller.signIn(.apple) }
            }
            action(copy("Continue with Google", "使用 Google 继续"), id: "auth.google", primary: false) {
                field = nil; Task { await controller.signIn(.google) }
            }
            Text(copy("or", "或")).font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
            TextField(copy("Email address", "邮箱地址"), text: $email)
                .font(.d1Body).keyboardType(.emailAddress).textContentType(.emailAddress)
                .textInputAutocapitalization(.never).autocorrectionDisabled().focused($field, equals: .email)
                .submitLabel(.continue)
                .onSubmit { field = nil; Task { await controller.requestCode(email: email) } }
                .padding(14).frame(minHeight: 52)
                .background(Color.d1BackgroundElevated, in: RoundedRectangle(cornerRadius: D1Radius.media))
                .accessibilityIdentifier("auth.email")
            action(copy("Continue with Email", "使用邮箱继续"), id: "auth.email.continue") {
                field = nil; Task { await controller.requestCode(email: email) }
            }
            .disabled(email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            HStack(spacing: 16) {
                Button(copy("Terms", "使用条款")) { policy = copy("Terms", "使用条款") }.frame(minHeight: 44)
                    .accessibilityIdentifier("auth.terms")
                Button(copy("Privacy Policy", "隐私政策")) { policy = copy("Privacy Policy", "隐私政策") }.frame(minHeight: 44)
                    .accessibilityIdentifier("auth.privacy")
            }.font(.d1Caption).buttonStyle(.plain).frame(minHeight: 44)
        }.disabled(controller.busy)
    }

    private var emailCode: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button { field = nil; code = ""; controller.cancelAuthentication() } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44, alignment: .leading)
            }.buttonStyle(.plain).accessibilityLabel(copy("Back", "返回")).accessibilityIdentifier("auth.code.back")
            entryHeading(copy("Enter your code", "输入验证码"))
            if let challenge = controller.challenge {
                Text(challenge.emailHint).font(.d1Body).foregroundStyle(Color.d1TextSecondary)
                if let demonstrationCode = challenge.demonstrationCode {
                    Text(copy("Demo code: ", "演示验证码：") + demonstrationCode + copy(" · No email was sent.", " · 没有发送邮件。"))
                        .font(.d1Caption).foregroundStyle(Color.d1TextSecondary).accessibilityIdentifier("auth.code.demo")
                }
                TextField(copy("6-digit code", "六位验证码"), text: $code)
                    .keyboardType(.numberPad).textContentType(.oneTimeCode).focused($field, equals: .code)
                    .font(.d1Settings.monospacedDigit()).tracking(6).padding(16)
                    .background(Color.d1BackgroundElevated, in: RoundedRectangle(cornerRadius: D1Radius.media))
                    .onChange(of: code) { _, value in code = String(value.filter { $0.isASCII && $0.isNumber }.prefix(6)) }
                    .accessibilityIdentifier("auth.code")
                action(copy("Continue", "继续"), id: "auth.code.verify") {
                    field = nil; Task { await controller.verify(code) }
                }.disabled(code.count != 6)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = max(0, Int(ceil(challenge.resendAfter.timeIntervalSince(context.date))))
                    Button(seconds == 0 ? copy("Resend code", "重新获取") : copy("Resend in ", "重新获取 · ") + String(seconds) + "s") {
                        code = ""; Task { await controller.resend() }
                    }.font(.d1Caption).buttonStyle(.plain).d1MinimumTouchTarget()
                        .disabled(seconds > 0 || controller.busy).accessibilityIdentifier("auth.code.resend")
                }
            }
        }.disabled(controller.busy)
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 20) {
            Image("D1NexleapDevice").resizable().scaledToFit().frame(maxWidth: .infinity).frame(height: 210)
                .accessibilityLabel("Nexleap One")
            entryHeading(copy("A little more present.", "多留意一点生活。")).accessibilityIdentifier("onboarding.title")
            Text(copy("Meet Nexleap One, then explore your moments in Life. You can revisit this guide anytime in Help.",
                      "先认识 Nexleap One，再到 Life 看看生活的片刻。以后也可以在帮助中重新查看这份说明。"))
                .font(.d1Body).foregroundStyle(Color.d1TextSecondary).lineSpacing(4)
            action(copy("Device basics · 7 short steps", "设备基础 · 7 个简短步骤"), id: "onboarding.basics", primary: false) { showBasics = true }
            action(copy("Start exploring", "开始探索"), id: "onboarding.continue") { controller.completeSetup() }
            Text(copy("Hardware is not connected in this demo. Continuing does not pair a device, request permissions or upload anything.",
                      "演示尚未连接硬件。继续不会配对设备、申请系统权限或上传任何内容。"))
                .font(.d1Description).foregroundStyle(Color.d1TextSecondary)
        }
    }

    private func entryHeading(_ title: String) -> some View {
        Text(title).font(.d1LargeTitle)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func action(_ title: String, id: String, primary: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity, minHeight: 28) }
            .buttonStyle(D1NoteActionStyle(primary: primary)).disabled(controller.busy).accessibilityIdentifier(id)
    }
}

struct NexleapBasicsStep: Identifiable {
    let id: Int
    let symbol: String
    let titleEN: String
    let titleZH: String
    let bodyEN: String
    let bodyZH: String
    static func boundedIndex(_ current: Int, movingBy delta: Int) -> Int {
        min(max(min(max(current, 0), all.count - 1) + min(max(delta, -1), 1), 0), all.count - 1)
    }
    static let all: [Self] = [
        .init(id: 0, symbol: "ear", titleEN: "Wear it naturally", titleZH: "自然地佩戴", bodyEN: "Place Nexleap One comfortably on your ears, with the camera facing forward. Adjust the fit before you begin.", bodyZH: "舒适地佩戴 Nexleap One，让相机朝向前方。开始前，先调整到适合自己的位置。"),
        .init(id: 1, symbol: "power", titleEN: "Power & volume", titleZH: "电源与音量", bodyEN: "Find the power and volume controls on the device. Follow the device’s feedback to confirm its state; the app does not infer that it is switched on.", bodyZH: "找到设备上的电源与音量控制。以设备反馈确认状态，App 不会推测设备已经开机。"),
        .init(id: 2, symbol: "camera", titleEN: "Choose how to capture", titleZH: "选择拍摄方式", bodyEN: "Manual capture is for something you choose to keep. Automatic capture records short video moments as you go about your day.", bodyZH: "主动拍摄，留下你想记录的事；无感拍摄，用短视频记录日常片刻。"),
        .init(id: 3, symbol: "hand.tap", titleEN: "Capture intentionally", titleZH: "主动留下这一刻", bodyEN: "Use the device’s capture control when something catches your attention. Manual videos remain whole in this version, rather than being silently shortened.", bodyZH: "遇到想留住的片刻，使用设备的拍摄控制。此版本完整保留入选的手动视频，不会悄悄把它剪短。"),
        .init(id: 4, symbol: "eye.slash", titleEN: "Stay in control", titleZH: "始终由我掌控", bodyEN: "Check the camera’s direction and respect people around you. Use the device’s privacy control when you do not want visual capture.", bodyZH: "确认相机朝向，也尊重身边的人。不想拍摄时，使用设备上的隐私控制。"),
        .init(id: 5, symbol: "record.circle", titleEN: "Automatic capture", titleZH: "无感拍摄", bodyEN: "Automatic capture records video, not still photos. A recording is at least 10 seconds; selected Live moments may use 2–5 seconds from it. Turn automatic capture on or off on Device.", bodyZH: "无感拍摄记录视频，不是静态照片。原始片段至少 10 秒，入选 Live 可以取其中 2～5 秒。在 Device 页面可以开启或关闭。"),
        .init(id: 6, symbol: "square.stack", titleEN: "From moments to memories", titleZH: "从片刻，到记忆", bodyEN: "Sync brings recordings to your phone. Processing organizes them into chapters in Life. Sync and cloud upload are separate actions; this demo uses local examples.", bodyZH: "同步先把素材带到手机，处理后再形成 Life 里的篇章。同步与上传云端是两件事；本演示使用本地示例内容。")
    ]
}

struct NexleapBasicsView: View {
    let language: D1AppLanguage
    let onClose: () -> Void
    @State private var index = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var titleFocused: Bool
    private func copy(_ en: String, _ zh: String) -> String { language.text(en, zh) }
    var body: some View {
        NavigationStack {
            ScrollView {
                let step = NexleapBasicsStep.all[index]
                VStack(alignment: .leading, spacing: 24) {
                    Text(copy("DEVICE BASICS", "设备基础") + " · \(index + 1) / 7")
                        .font(.d1CaptionEmphasis).foregroundStyle(Color.d1TextSecondary)
                        .accessibilityIdentifier("basics.progress")
                    Image(systemName: step.symbol).font(.system(size: 40, weight: .light))
                        .frame(maxWidth: .infinity, minHeight: 156)
                        .background(Color.d1BackgroundElevated, in: RoundedRectangle(cornerRadius: D1Radius.sheet)).accessibilityHidden(true)
                    Text(copy(step.titleEN, step.titleZH)).font(.d1LargeTitle)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                        .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.78)
                        .accessibilityFocused($titleFocused)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("basics.title")
                    Text(copy(step.bodyEN, step.bodyZH)).font(.d1Body).lineSpacing(5)
                        .foregroundStyle(Color.d1TextSecondary)
                    HStack(spacing: 12) {
                        if index > 0 {
                            Button(copy("Previous", "上一步")) { change(-1) }
                                .buttonStyle(D1NoteActionStyle()).accessibilityIdentifier("basics.previous")
                        }
                        Spacer()
                        Button(copy(index == 6 ? "Done" : "Continue", index == 6 ? "完成" : "继续")) {
                            if index == 6 { onClose() } else { change(1) }
                        }.buttonStyle(D1NoteActionStyle(primary: true)).accessibilityIdentifier("basics.next")
                    }
                }.padding(D1Spacing.screen).id(index)
            }.id(index).d1ScreenBackground().navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) {
                    Button(action: onClose) { Image(systemName: "xmark") }
                        .accessibilityLabel(copy("Close guide", "关闭说明")).accessibilityIdentifier("basics.close")
                } }
                .accessibilityIdentifier("basics.screen")
                .tint(Color.d1TextPrimary)
        }
    }
    private func change(_ delta: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            index = NexleapBasicsStep.boundedIndex(index, movingBy: delta)
        }
        titleFocused = true
    }
}

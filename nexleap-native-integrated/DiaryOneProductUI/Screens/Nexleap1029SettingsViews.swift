import SwiftUI

/// Figma 8239:30763. This edits the phone-side mapping; it never acknowledges hardware.
struct NexleapLeftDialSheet: View {
    let language: D1AppLanguage
    @AppStorage(NexleapDialPreferences.longVideoSecondsKey) private var savedSeconds = NexleapDialPreferences.defaultLongVideoSeconds
    @State private var duration: NexleapLongVideoDuration = .twoMinutes
    @State private var confirmDiscard = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var dirty: Bool { duration.rawValue != savedSeconds }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(language.text("Capture mode", "拍摄模式")).font(.d1BodyEmphasis)
                Spacer()
                Button(action: requestClose) { Image(systemName: "xmark").font(.system(size: 14, weight: .medium)).d1MinimumTouchTarget() }
                    .buttonStyle(.plain).accessibilityLabel(language.text("Close", "关闭"))
                    .accessibilityIdentifier("device.dial.close")
            }
            Text(language.text("Left dial · Turn 20° to move one step.", "左侧圆盘 · 每转动 20° 切换一档。"))
                .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
            VStack(spacing: 0) {
                ForEach(NexleapCaptureMode.allCases) { mode in
                    Divider().overlay(Color.d1BorderSubtle)
                    HStack(spacing: 16) {
                        Text(String(format: "%02d", mode.rawValue + 1)).font(.d1Metadata).foregroundStyle(Color.d1TextSecondary)
                        Text(mode.title(in: language)).font(.d1Fragment)
                        Spacer(minLength: 8)
                        if mode == .photo {
                            Text(language.text("Default", "默认")).font(.d1Metadata).foregroundStyle(Color.d1TextSecondary)
                        } else if mode == .longVideo {
                            Picker(language.text("Long video duration", "长视频时长"), selection: $duration) {
                                ForEach(NexleapLongVideoDuration.allCases) { value in Text(value.title(in: language)).tag(value) }
                            }
                            .pickerStyle(.segmented).frame(maxWidth: 132)
                            .accessibilityIdentifier("device.dial.duration")
                        }
                    }
                    .frame(minHeight: 44)
                }
            }
            Text(language.text("Up → next · Down → previous · Cycles through all four.", "向上切换下一档，向下返回上一档，四档循环。"))
                .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                savedSeconds = duration.rawValue
                dismiss()
            } label: {
                Text(language.text("Save", "保存")).font(.d1Action).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain).foregroundStyle(Color.d1ButtonInk)
            .background(Color.d1TextPrimary, in: RoundedRectangle(cornerRadius: D1Radius.media))
            .opacity(dirty ? 1 : 0.35)
            .disabled(!dirty)
            .accessibilityIdentifier("device.dial.save")
        }
        .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 12)
        .foregroundStyle(Color.d1TextPrimary)
        .presentationBackground(Color.d1BackgroundElevated)
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(430), .large])
        .presentationDragIndicator(.visible).presentationCornerRadius(24)
        .interactiveDismissDisabled(dirty)
        .background(SheetDismissAttemptObserver(blocked: dirty, onAttempt: requestClose))
        .onAppear { duration = NexleapLongVideoDuration(rawValue: savedSeconds) ?? .twoMinutes }
        .confirmationDialog(language.text("Discard unsaved changes?", "放弃未保存的修改？"), isPresented: $confirmDiscard) {
            Button(language.text("Discard Changes", "放弃修改"), role: .destructive) { dismiss() }
            Button(language.text("Keep Editing", "继续编辑"), role: .cancel) { }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("device.dial.sheet")
    }
    private func requestClose() { if dirty { confirmDiscard = true } else { dismiss() } }
}

/// Figma 8243:31166. Product prices are a catalog, never a receipt or entitlement.
struct NexleapStoragePlanView: View {
    let language: D1AppLanguage
    @State private var selectedPlan: NexleapStoragePlan?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(language.text("More room for my memories.", "为我的回忆留出更多空间。"))
                    .font(.d1SectionTitle).padding(.top, 12)
                Text(language.text("60 GB included. Choose a plan when I need more space.", "免费提供 60 GB，需要时可选择更大空间。"))
                    .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                VStack(spacing: 12) {
                    ForEach(NexleapStoragePlan.catalog) { plan in
                        Button { selectedPlan = plan } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(plan.capacityLabel).font(.d1SectionTitle)
                                    Spacer()
                                    if plan.monthlyUSD == 0 {
                                        Text(language.text("Included", "免费提供")).font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                                    }
                                }
                                Text(plan.monthlyUSD == 0 ? language.text("Free", "免费") : language.text("US$\(plan.monthlyUSD) / month", "US$\(plan.monthlyUSD) / 月"))
                                    .font(.d1Body)
                                Text(language.text("Cloud storage", "云存储")).font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                            .background(Color.d1BackgroundSubtle, in: RoundedRectangle(cornerRadius: D1Radius.sheet))
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("account.storage.plan.\(plan.id)")
                    }
                }
                Text(language.text("Plan preview. Purchasing and billing aren’t connected in this build.", "方案预览。此版本尚未接入购买与账单服务。"))
                    .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
            }
            .padding(.horizontal, 20).padding(.bottom, 32)
        }
        .d1ScreenBackground().navigationTitle(language.text("Storage plan", "存储方案"))
        .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
        .preference(key: D1HidesTabBarPreference.self, value: true)
        .preference(key: D1ModalBackdropPreference.self, value: selectedPlan != nil)
        .accessibilityIdentifier("account.storage.screen")
        .sheet(item: $selectedPlan) { plan in
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(plan.capacityLabel).font(.d1SectionTitle)
                    Spacer()
                    Button(language.text("Done", "完成")) { selectedPlan = nil }.font(.d1Action).d1MinimumTouchTarget()
                }
                Text(plan.monthlyUSD == 0 ? language.text("60 GB is the free storage tier.", "60 GB 为免费存储方案。") : language.text("US$\(plan.monthlyUSD) per month", "每月 US$\(plan.monthlyUSD)"))
                    .font(.d1Body)
                Text(language.text("This is a plan preview. No payment has been made and your storage plan has not changed.", "这是方案预览。未产生付款，你的存储方案没有改变。"))
                    .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
            }
            .padding(24).presentationDetents([.medium]).presentationDragIndicator(.visible)
            .presentationBackground(Color.d1BackgroundElevated)
        }
    }
}

/// Wraps content in semantic reading order without fixed columns or truncation.
struct NexleapInterestFlow: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 353
        return arrange(subviews, width: width).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = arrange(subviews, width: bounds.width)
        for (index, point) in layout.points.enumerated() {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: ProposedViewSize(size))
        }
    }
    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, points: [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        var points: [CGPoint] = []
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0 && x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            points.append(CGPoint(x: x, y: y)); x += size.width + spacing; rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: width, height: y + rowHeight), points)
    }
}

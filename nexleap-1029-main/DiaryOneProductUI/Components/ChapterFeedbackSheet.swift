import SwiftUI

/// UI-DEV-031: the small Chapter exclamation opens a local feedback form.
struct ChapterFeedbackSheet: View {
    let reference: MemoryReference
    let store: any ChapterFeedbackStore
    let language: D1AppLanguage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var reason: ChapterFeedbackReason?
    @State private var note = ""
    @State private var original: ChapterFeedback?
    @State private var loading = true
    @State private var loadFailed = false
    @State private var saveFailed = false
    @State private var busy = false
    @State private var saved = false
    @State private var discard = false
    @State private var detent: PresentationDetent = .height(570)
    @FocusState private var focused: Bool
    private var dirty: Bool { !loading && (reason != original?.reason || note != (original?.note ?? "")) }
    private func copy(_ en: String, _ zh: String) -> String { language.text(en, zh) }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                    Text(copy("Report an issue", "反馈问题")).font(.d1ChapterTitle)
                    Spacer()
                    Button(action: close) { Image(systemName: "xmark").frame(width: 44, height: 44) }
                        .buttonStyle(.plain).accessibilityLabel(copy("Close", "关闭"))
                        .accessibilityIdentifier("chapter.feedback.close").disabled(busy)
            }.padding(.horizontal, 20).padding(.top, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                if loading { ProgressView() }
                else if loadFailed {
                    Text(copy("Couldn’t load saved feedback. It hasn’t been overwritten.", "无法读取已保存的反馈，旧内容未被覆盖。"))
                        .font(.d1Body).foregroundStyle(Color.d1TextSecondary)
                    Button(copy("Try again", "重试")) { Task { await load() } }.buttonStyle(D1NoteActionStyle())
                } else {
                    Text(copy("What didn’t feel right?", "哪里不太准确？")).font(.d1Body)
                    VStack(spacing: 0) {
                        ForEach(ChapterFeedbackReason.allCases, id: \.self) { value in
                            Button { reason = value; saved = false } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: reason == value ? "largecircle.fill.circle" : "circle").font(.system(size: 20))
                                    Text(value.title(language)).font(.d1Body).multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }.frame(minHeight: 48).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityValue(reason == value ? copy("Selected", "已选") : "")
                                .accessibilityIdentifier("chapter.feedback.reason." + value.rawValue)
                        }
                    }.disabled(busy)
                    Text(copy("Anything else? (optional)", "补充说明（选填）")).font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                    TextEditor(text: $note).font(.d1Body).scrollContentBackground(.hidden).focused($focused)
                        .frame(height: 82).padding(8).background(Color.d1BackgroundBase, in: RoundedRectangle(cornerRadius: D1Radius.media))
                        .disabled(busy).accessibilityLabel(copy("Feedback note", "反馈说明")).accessibilityIdentifier("chapter.feedback.note")
                    Text(copy("Saved on this device only. Nothing is uploaded or sent to the algorithm; your memory stays unchanged.", "仅保存在本机，不会上传或交给算法，当前记忆内容保持不变。"))
                        .font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                    if saveFailed { Text(copy("Couldn’t save. Your edits are still here; try again.", "保存失败，编辑内容仍保留，请重试。"))
                        .font(.d1Caption).accessibilityIdentifier("chapter.feedback.error") }
                    if saved { Text(copy("Saved on this device", "已保存在本机")).font(.d1CaptionEmphasis).accessibilityIdentifier("chapter.feedback.saved") }
                }
                }.padding(20)
            }
            if !loading && !loadFailed {
                Button(copy(busy ? "Saving…" : "Save on this device", busy ? "保存中…" : "保存在本机")) { Task { await save() } }
                    .buttonStyle(D1NoteActionStyle(primary: true)).disabled(reason == nil || !dirty || busy)
                    .accessibilityIdentifier("chapter.feedback.save")
                    .padding(.horizontal, 20).padding(.vertical, 12)
            }
        }
        .scrollDismissesKeyboard(.interactively).foregroundStyle(Color.d1TextPrimary).tint(Color.d1TextPrimary)
        .background(Color.d1BackgroundElevated).presentationBackground(Color.d1BackgroundElevated)
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(570), .large], selection: $detent)
        .presentationCornerRadius(D1Radius.sheet).presentationDragIndicator(.visible)
        .interactiveDismissDisabled(dirty || busy)
        .background(SheetDismissAttemptObserver(blocked: dirty || busy, onAttempt: close))
        .task { await load() }
        .onChange(of: note) { _, _ in saved = false }
        .onChange(of: focused) { _, value in detent = value || dynamicTypeSize.isAccessibilitySize ? .large : .height(570) }
        .onAppear { if dynamicTypeSize.isAccessibilitySize { detent = .large } }
        .confirmationDialog(copy("Discard unsaved changes?", "放弃未保存的修改？"), isPresented: $discard) {
            Button(copy("Discard Changes", "放弃修改"), role: .destructive) { dismiss() }
            Button(copy("Keep Editing", "继续编辑"), role: .cancel) {}
        }
    }
    private func close() {
        guard !busy else { return }
        focused = false
        if dirty { discard = true } else { dismiss() }
    }
    private func load() async {
        loading = true; loadFailed = false
        defer { loading = false }
        do { original = try await store.load(for: reference); reason = original?.reason; note = original?.note ?? "" }
        catch { loadFailed = true }
    }
    private func save() async {
        guard let reason, !busy else { return }
        focused = false; busy = true; saveFailed = false
        defer { busy = false }
        let value = ChapterFeedback(reference: reference, reason: reason, note: note, savedAt: Date())
        do { try await store.save(value); original = value; saved = true }
        catch { saveFailed = true }
    }
}

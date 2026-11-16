import SwiftUI

/// Fetching and presentation are separate. Demo and service results share the same
/// Chapter layout, but never share repositories, IDs, notes or media fallbacks.
struct MemoryDetailView: View {
    let reference: MemoryReference
    let repository: any MemoryDetailRepository
    let noteStore: any UserStoryStore
    var onStoryChanged: () -> Void = {}
    @State private var detail: MemoryDetailVM?
    @State private var loading = true
    @State private var failed = false
    @Environment(\.locale) private var locale
    private var zh: Bool { locale.language.languageCode?.identifier == "zh" }

    var body: some View {
        Group {
            if let detail {
                DemoMemoryDetailView(detail: detail, noteStore: noteStore, onStoryChanged: onStoryChanged)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    Text(loading ? (zh ? "正在打开这段回忆…" : "Opening this memory…") :
                         failed ? (zh ? "暂时无法打开这段回忆。" : "Couldn’t open this memory.") :
                         (zh ? "这段回忆已不可用。" : "This memory is no longer available."))
                        .font(.d1Body).foregroundStyle(Color.d1TextSecondary)
                    if !loading {
                        Button(zh ? "重试" : "Try again") { Task { await loadDetail() } }
                            .buttonStyle(D1NoteActionStyle())
                    }
                    Spacer()
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("screen.memoryDetail")
            }
        }
        .d1ScreenBackground()
        .navigationTitle("").navigationBarTitleDisplayMode(.inline).toolbarRole(.editor)
        .toolbar(detail == nil ? .visible : .hidden, for: .navigationBar).toolbar(.hidden, for: .tabBar)
        .task(id: reference) { await loadDetail() }
    }
    private func loadDetail() async {
        loading = true; failed = false
        do {
            let value = try await repository.detail(for: reference)
            guard !Task.isCancelled else { return }
            detail = value; loading = false
        } catch {
            guard !Task.isCancelled else { return }
            failed = true; loading = false
        }
    }
}

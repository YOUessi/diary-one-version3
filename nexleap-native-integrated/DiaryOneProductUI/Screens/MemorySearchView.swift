import SwiftUI

/// APP071: additive Figma basic-search phase, not the deferred semantic-search UI.
struct MemorySearchView: View {
    let store: MemorySearchPresentationStore
    let focusRequestToken: Int
    var onBack: (() -> Void)? = nil
    let onOpen: (MemoryReference) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @FocusState private var focused: Bool
    @State private var consumedFocusToken: Int?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: D1Spacing.section) {
                HStack(spacing: D1Spacing.compact) {
                    Button {
                        focused = false
                        store.suspend()
                        if let onBack { onBack() } else { dismiss() }
                    } label: {
                        Image(systemName: "chevron.left").font(.body.weight(.medium))
                            .frame(width: 44, height: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Back")
                    .accessibilityIdentifier("search.back")
                    Text("Memory").font(.d1LargeTitle)
                        .accessibilityIdentifier("screen.memory.title")
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)

                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.body.weight(.regular))
                        .foregroundStyle(Color.d1TextSecondary)
                        .frame(width: 22, height: 22).accessibilityHidden(true)
                    TextField("Find your memories", text: Binding(
                        get: { store.query }, set: { store.editQuery($0) }
                    ), prompt: Text("Find your memories").foregroundColor(.d1TextSecondary))
                    .font(.d1Body).foregroundStyle(Color.d1TextPrimary)
                    .focused($focused).submitLabel(.search)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onSubmit(submit)
                    .accessibilityIdentifier(D1AccessibilityID.memorySearch)
                }
                .padding(.horizontal, 14).padding(.vertical, 12).frame(minHeight: 48)
                .background(Color.d1BackgroundElevated, in: RoundedRectangle(cornerRadius: D1Radius.media))

                searchContent
                Color.clear.frame(height: 100)
            }
            .padding(.horizontal, D1Spacing.screen).padding(.top, D1Spacing.content)
        }
        .scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
        .d1ScreenBackground()
        .toolbar(.hidden, for: .navigationBar, .tabBar)
        .accessibilityIdentifier("screen.memorySearch")
        .onAppear(perform: requestFocusIfNeeded)
        .onChange(of: focusRequestToken) { _, _ in requestFocusIfNeeded() }
        .task { await store.revalidate() }
        .onDisappear { focused = false; store.suspend() }
    }

    @ViewBuilder private var searchContent: some View {
        switch store.phase {
        case .idle:
            VStack(alignment: .leading, spacing: D1Spacing.compact) {
                Text("Search words in titles, stories, saved notes, and tags.")
                    .font(.d1Body).foregroundStyle(Color.d1TextSecondary)
                    .frame(minHeight: 48, alignment: .topLeading)
                Text("Try: coffee").font(.d1Caption).foregroundStyle(Color.d1TextTertiary)
            }
            .accessibilityIdentifier("search.guidance")
        case .loading:
            HStack(spacing: 10) {
                Circle().fill(Color.d1TextTertiary).frame(width: 8, height: 8).accessibilityHidden(true)
                Text("Searching memories…").font(.d1Body).foregroundStyle(Color.d1TextSecondary)
            }.frame(minHeight: 44).accessibilityIdentifier("search.loading")
        case .results:
            Text(store.rows.count == 1 ? "1 memory" : "\(store.rows.count) memories")
                .font(.d1Caption).foregroundStyle(Color.d1TextTertiary)
                .accessibilityIdentifier("search.count")
            ForEach(store.rows) { row in
                Button {
                    focused = false
                    Task { if let reference = await store.referenceToOpen(row.id) { onOpen(reference) } }
                } label: { resultRow(row) }
                .buttonStyle(.plain).accessibilityIdentifier("search.result.\(row.id)")
            }
        case .noResults:
            Text("No memories found for this search.").font(.d1BodyEmphasis)
                .frame(minHeight: 48, alignment: .topLeading)
                .accessibilityIdentifier("search.noResults")
            Text("Try fewer or different words.").font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                .frame(minHeight: 36, alignment: .topLeading)
        case .failed, .unavailable:
            Text("Couldn’t search memories.").font(.d1BodyEmphasis)
                .frame(minHeight: 24, alignment: .topLeading).accessibilityIdentifier("search.failed")
            Text("Please try again.").font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                .frame(minHeight: 36, alignment: .topLeading)
            Button("Try Again", action: submit).font(.d1CaptionEmphasis)
                .frame(minWidth: 100, minHeight: 44).contentShape(Rectangle())
                .buttonStyle(.plain).accessibilityIdentifier("search.retry")
        }
    }

    private func resultRow(_ row: MemorySearchRow) -> some View {
        HStack(alignment: .top, spacing: 14) {
            LocalMediaThumbnail(media: row.heroMedia)
                .frame(width: 112, height: 112)
                .clipShape(RoundedRectangle(cornerRadius: D1Radius.media))
            VStack(alignment: .leading, spacing: 7) {
                Text(row.title).font(.d1BodyEmphasis).fixedSize(horizontal: false, vertical: true)
                Text(row.dateLabel).font(.d1Caption).foregroundStyle(Color.d1TextTertiary)
                if !row.tags.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { tags(row) }
                        VStack(alignment: .leading, spacing: 6) { tags(row) }
                    }
                }
                Text(row.excerpt).font(.d1Caption).foregroundStyle(Color.d1TextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func tags(_ row: MemorySearchRow) -> some View {
        ForEach(Array(row.tags.prefix(2).enumerated()), id: \.offset) { _, tag in
            MemoryTag(label: tag, tone: .neutral)
        }
    }

    private func submit() {
        focused = false
        Task { await store.submit(localeIdentifier: locale.identifier) }
    }

    private func requestFocusIfNeeded() {
        guard consumedFocusToken != focusRequestToken else { return }
        consumedFocusToken = focusRequestToken
        focused = true
    }
}

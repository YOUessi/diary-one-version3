import SwiftUI

/// Measure actual visual lines at the current width, language and Dynamic Type.
/// No character-count heuristic: even a short note may wrap past five lines.
struct CollapsibleStoryText: View {
    let text: String
    let language: D1AppLanguage
    @State private var expanded = false
    @State private var heights: [String: CGFloat] = [:]
    private var overflows: Bool { (heights["full"] ?? 0) > (heights["collapsed"] ?? .infinity) + 1 }
    private var styled: Text { Text(text).font(.d1Body).foregroundColor(.d1TextSecondary) }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            styled.lineSpacing(4).lineLimit(expanded ? nil : 5)
                .overlay(alignment: .topLeading) {
                    measured("full", limit: nil)
                    measured("collapsed", limit: 5)
                }
                .padding(.leading, 14)
                .overlay(alignment: .leading) { Color.d1AccentFill.opacity(0.5).frame(width: 2) }
                .accessibilityIdentifier("note.savedText")
            if overflows {
                Button(language.text(expanded ? "Show less" : "Read more", expanded ? "收起" : "展开")) { expanded.toggle() }
                    .font(.d1CaptionEmphasis).frame(minHeight: 44).buttonStyle(.plain)
                    .accessibilityIdentifier("note.expand")
            }
        }
        .onPreferenceChange(StoryHeightKey.self) { heights = $0 }
        .onChange(of: text) { _, _ in expanded = false }
    }
    private func measured(_ key: String, limit: Int?) -> some View {
        styled.lineSpacing(4).lineLimit(limit).fixedSize(horizontal: false, vertical: true).hidden()
            .background(GeometryReader { geometry in
                Color.clear.preference(key: StoryHeightKey.self, value: [key: geometry.size.height])
            })
            .accessibilityHidden(true).allowsHitTesting(false)
    }
}
private struct StoryHeightKey: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) { value.merge(nextValue(), uniquingKeysWith: { _, new in new }) }
}

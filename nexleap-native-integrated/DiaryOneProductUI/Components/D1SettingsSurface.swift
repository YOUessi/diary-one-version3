import SwiftUI

/// The shared interior treatment for Device and Account settings.
/// Uses the native grouped container and navigation stack so back-swipe,
/// safe areas, Dynamic Type, and VoiceOver remain system-owned.
private struct D1SettingsSurface: ViewModifier {
    let title: Text

    func body(content: Content) -> some View {
        content
            .listStyle(.insetGrouped)
            .listSectionSpacing(D1Spacing.content)
            .environment(\.defaultMinListRowHeight, 60)
            .scrollContentBackground(.hidden)
            .d1ScreenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .tint(Color.d1TextPrimary)
            .preference(key: D1HidesTabBarPreference.self, value: true)
    }
}

extension View {
    func d1SettingsSurface(title: Text) -> some View {
        modifier(D1SettingsSurface(title: title))
    }
}

struct D1SettingsIntroduction: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.d1Caption)
            .foregroundStyle(Color.d1TextSecondary)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// A settings row label without account-home list modifiers leaking into it.
struct D1SettingsLabel: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: D1Spacing.micro) {
            Text(verbatim: title)
                .font(.d1Body)
                .foregroundStyle(Color.d1TextPrimary)
            if let subtitle {
                Text(verbatim: subtitle)
                    .font(.d1Caption)
                    .foregroundStyle(Color.d1TextSecondary)
                    .lineSpacing(3)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, D1Spacing.micro)
        // Let the enclosing Toggle or NavigationLink own its accessibility
        // element. Combining here creates a nested element inside a control.
    }
}

import SwiftUI

struct AppTabBar: View {
    @Binding var selection: ProductTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ProductTab.allCases) { tab in
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 2) {
                        ProductTabGlyph(tab: tab, isSelected: selection == tab)
                            .frame(width: 24, height: 22)

                        Text(LocalizedStringKey(tab.displayTitle))
                            .font(.caption)
                            .foregroundStyle(
                                selection == tab ? Color.d1TextPrimary : Color.d1TextTertiary
                            )
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 16)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .d1MinimumTouchTarget()
                .frame(maxWidth: .infinity)
                .accessibilityLabel(Text(LocalizedStringKey(tab.displayTitle)))
                .accessibilityIdentifier(D1AccessibilityID.tab(tab))
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .padding(.horizontal, D1Spacing.compact)
        .frame(maxWidth: .infinity)
        .frame(height: D1Metric.tabBarHeight)
        .background(Color.d1BackgroundElevated, in: Capsule())
        .overlay {
            Capsule().strokeBorder(Color.d1BorderSubtle.opacity(0.45), lineWidth: 0.5)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .shadow(color: .black.opacity(0.08), radius: 16, x: 0, y: 4)

    }
}

private struct ProductTabGlyph: View {
    let tab: ProductTab
    let isSelected: Bool

    private var color: Color {
        isSelected ? .d1TextPrimary : .d1TextSecondary
    }

    // UI-DEV-038: the user selected family B. Keep legacy assets and routing
    // untouched; selected geometry differs only by its approved stroke weight.
    private var familyBAssetName: String {
        let base: String
        switch tab {
        case .diary: base = "D1LifeTabB"
        case .memory: base = "D1MemoryTabB"
        case .device: base = "D1DeviceTabB"
        case .account: base = "D1AccountGlyph"
        }
        return base + (isSelected && tab != .account ? "Selected" : "")
    }

    var body: some View {
        if tab != .account {
            Image(familyBAssetName)
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .foregroundStyle(color)
                .accessibilityHidden(true)
        } else {
            Image("D1AccountGlyph")
                .resizable()
                .renderingMode(.template)
                .foregroundStyle(color)
        }
    }
}

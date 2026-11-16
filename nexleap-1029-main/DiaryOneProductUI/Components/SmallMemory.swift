import SwiftUI

struct SmallMemory: View {
    let model: SmallMemoryVM

    var body: some View {
        HStack(spacing: D1Spacing.small) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color.d1AccentFill)
                .frame(width: 4, height: 4)
                .accessibilityHidden(true)

            Text(model.text)
                .font(.d1Fragment)
                .foregroundStyle(Color.d1TextSecondary)
                .lineSpacing(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}

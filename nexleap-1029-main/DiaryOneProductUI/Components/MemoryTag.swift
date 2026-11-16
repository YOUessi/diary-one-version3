import SwiftUI

struct MemoryTag: View {
    enum Tone {
        case primary
        case neutral
    }

    let label: String
    let tone: Tone

    var body: some View {
        Text(label)
            .font(.d1CaptionEmphasis)
            .foregroundStyle(tone == .primary ? Color.d1TextPrimary : Color.d1TextSecondary)
            .lineLimit(1)
            .padding(.horizontal, D1Spacing.compact)
            .frame(height: 26)
            .background(
                tone == .primary ? Color.d1AccentSubtle : Color.d1BackgroundSubtle,
                in: Capsule()
            )
            .accessibilityAddTraits(.isStaticText)
    }
}

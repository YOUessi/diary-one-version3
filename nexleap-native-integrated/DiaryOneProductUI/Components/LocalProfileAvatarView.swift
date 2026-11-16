import SwiftUI
import UIKit

struct LocalProfileAvatarView: View {
    let displayName: String
    let jpegData: Data?
    let size: CGFloat

    var body: some View {
        Group {
            if let jpegData, let image = UIImage(data: jpegData) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(String(displayName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)).uppercased())
                    .font(size > 56 ? .d1SectionTitle : .d1ChapterTitle)
                    .foregroundStyle(Color.d1TextPrimary)
            }
        }
        .frame(width: size, height: size)
        .background(Color.d1BackgroundSubtle)
        .clipShape(Circle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Profile avatar")
    }
}

import Foundation
import Testing
import UIKit
@testable import DiaryOneInternal

@MainActor
struct APP118LaunchContractTests {
    @Test func operatingSystemLaunchUsesAnOpaqueBlackAssetInBothAppearances() throws {
        let launch = try #require(Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen") as? [String: Any])
        #expect(launch["UIColorName"] as? String == "NexleapLaunchBackground")
        let color = try #require(UIColor(named: "NexleapLaunchBackground"))
        for style: UIUserInterfaceStyle in [.light, .dark] {
            let resolved = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
            var red: CGFloat = -1, green: CGFloat = -1, blue: CGFloat = -1, alpha: CGFloat = -1
            #expect(resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
            #expect(red == 0 && green == 0 && blue == 0 && alpha == 1)
        }
    }
}

import Testing
import UIKit
@testable import DiaryOneInternal

@MainActor
struct APP118TabIconBTests {
    @Test(arguments: ["Life", "Memory", "Device"])
    func chosenFamilyHasSquareRestingAndSelectedAssets(_ name: String) throws {
        let resting = try #require(UIImage(named: "D1\(name)TabB"))
        let selected = try #require(UIImage(named: "D1\(name)TabBSelected"))
        #expect(resting.size == CGSize(width: 24, height: 24))
        #expect(selected.size == CGSize(width: 24, height: 24))
        let restingPixels = try #require(resting.pngData())
        let selectedPixels = try #require(selected.pngData())
        #expect(restingPixels != selectedPixels, "Selected uses a stronger stroke, not a different symbol.")
    }

    @Test func approvedAccountAssetRemainsAvailable() throws {
        let account = try #require(UIImage(named: "D1AccountGlyph"))
        #expect(account.size == CGSize(width: 24, height: 22))
    }
}

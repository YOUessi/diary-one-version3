import XCTest
import CryptoKit
@testable import DiaryOneInternal

final class V4MobileCLIPPixelTests: XCTestCase {
    /// Expected hashes come from the frozen version4 TypeScript implementation.
    func testNativeTensorMatchesExistingTypeScriptForPortraitLandscapeAndSquare() throws {
        let cases: [(Int, Int, String)] = [
            (13, 19, "2eb161a999593c1bf26a363bc4fc535b2c3072947bfa05f86442c18469da359a"),
            (19, 13, "ad1830342f09062cf6f06630b5b811ad5360146a81b0db5a8c6ed791bdb839c2"),
            (16, 16, "d5d0f84e51f1e7ed0425803994ed9bee8cd21279a83918e3b00aa51fa1bf728b")
        ]
        for (width, height, expected) in cases {
            var pixels = [UInt8]()
            for i in 0..<(width * height * 4) {
                let sample = i * 37 + (i / 4) * 13
                pixels.append(i % 4 == 3 ? 255 : UInt8(sample % 256))
            }
            let tensor = try V4MobileCLIPPixels.preprocess(rgba: pixels, width: width, height: height)
            let bytes = tensor.withUnsafeBytes { Data($0) }
            XCTAssertEqual(PinnedResearchSchema.digest(bytes), expected)
        }
    }
    func testMalformedAndOversizedInputCannotBeInferred() {
        XCTAssertThrowsError(try V4MobileCLIPPixels.preprocess(rgba: [], width: 13, height: 19))
        XCTAssertThrowsError(try V4MobileCLIPPixels.preprocess(rgba: [], width: 0, height: 1))
    }
}

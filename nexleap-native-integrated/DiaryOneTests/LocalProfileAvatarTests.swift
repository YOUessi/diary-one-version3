import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import DiaryOneInternal

struct LocalProfileAvatarTests {
    @Test func normalizedAvatarIsBoundedSquareJPEGAndCenterCropped() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("wide.png")
        try writeImage(width: 1_600, height: 800, to: url) { context in
            context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 1_600, height: 800))
            context.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1))
            context.fill(CGRect(x: 400, y: 0, width: 800, height: 800))
            context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
            context.fill(CGRect(x: 1_200, y: 0, width: 400, height: 800))
        }
        let original = try Data(contentsOf: url)
        let normalized = try LocalProfileAvatarNormalizer.normalize(fileURL: url)
        let image = try decodedImage(normalized)
        #expect(image.width == image.height)
        #expect(image.width > 0 && image.width <= 512)
        #expect(normalized.count <= 512 * 1_024)
        #expect(normalized.prefix(2) == Data([0xff, 0xd8]))
        #expect(normalized.suffix(2) == Data([0xff, 0xd9]))
        try LocalProfileRules.validateAvatar(normalized)
        for point in [(0.1, 0.1), (0.9, 0.1), (0.1, 0.9), (0.9, 0.9), (0.5, 0.5)] {
            let sample = try pixel(in: image, x: point.0, y: point.1)
            #expect(sample.green > 220 && sample.red < 35 && sample.blue < 35)
        }
        #expect(try Data(contentsOf: url) == original)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["wide.png"])
    }

    @Test func largeSquareIsReducedAndSmallPhotoIsNotUpscaled() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        for (input, expected) in [(1_600, 512), (64, 64)] {
            let url = directory.appendingPathComponent("square-\(input).png")
            try writeImage(width: input, height: input, to: url)
            let image = try decodedImage(LocalProfileAvatarNormalizer.normalize(fileURL: url))
            #expect(image.width == expected && image.height == expected)
        }
    }

    @Test func orientationIsAppliedToPixelsIncludingMirroredAndRotatedPhotos() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        var corners: [Int: [RGB]] = [:]
        for orientation in [1, 2, 3, 6, 8] {
            let url = directory.appendingPathComponent("orientation-\(orientation).jpg")
            try writeImage(width: 120, height: 120, to: url, type: .jpeg,
                           properties: [kCGImagePropertyOrientation: orientation]) { context in
                for (x, y, color) in [
                    (0, 0, CGColor(red: 1, green: 0, blue: 0, alpha: 1)),
                    (60, 0, CGColor(red: 0, green: 1, blue: 0, alpha: 1)),
                    (0, 60, CGColor(red: 0, green: 0, blue: 1, alpha: 1)),
                    (60, 60, CGColor(red: 1, green: 1, blue: 0, alpha: 1))
                ] {
                    context.setFillColor(color)
                    context.fill(CGRect(x: x, y: y, width: 60, height: 60))
                }
            }
            let data = try LocalProfileAvatarNormalizer.normalize(fileURL: url)
            let image = try decodedImage(data)
            corners[orientation] = try [(0.2, 0.2), (0.8, 0.2), (0.2, 0.8), (0.8, 0.8)]
                .map { try pixel(in: image, x: $0.0, y: $0.1) }
            let properties = try imageProperties(data)
            let outputOrientation = properties[kCGImagePropertyOrientation] as? Int
            #expect(outputOrientation == nil || outputOrientation == 1)
        }
        let upright = try #require(corners[1])
        let mirrored = try #require(corners[2])
        let upsideDown = try #require(corners[3])
        let clockwise = try #require(corners[6])
        let anticlockwise = try #require(corners[8])
        for index in 0..<4 {
            #expect(mirrored[index].isClose(to: upright[[1, 0, 3, 2][index]]))
            #expect(upsideDown[index].isClose(to: upright[[3, 2, 1, 0][index]]))
            #expect(clockwise[index].isClose(to: anticlockwise[[3, 2, 1, 0][index]]))
            #expect(!clockwise[index].isClose(to: upright[index]))
        }
    }

    @Test func originalGPSCameraAndEXIFMetadataAreNotPassedThrough() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("metadata.jpg")
        let marker = "synthetic-private-avatar-fixture"
        try writeImage(width: 160, height: 120, to: url, type: .jpeg, properties: [
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 31.2, kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 121.5, kCGImagePropertyGPSLongitudeRef: "E"
            ],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: marker, kCGImagePropertyTIFFModel: marker],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifUserComment: marker,
                kCGImagePropertyExifDateTimeOriginal: "2020:01:02 03:04:05"
            ]
        ])
        let original = try imageProperties(Data(contentsOf: url))
        #expect(original[kCGImagePropertyGPSDictionary] != nil)
        #expect((original[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFArtist] as? String == marker)
        let normalized = try LocalProfileAvatarNormalizer.normalize(fileURL: url)
        let properties = try imageProperties(normalized)
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        #expect(tiff?[kCGImagePropertyTIFFArtist] == nil)
        #expect(tiff?[kCGImagePropertyTIFFModel] == nil)
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifUserComment] == nil)
        #expect(exif?[kCGImagePropertyExifDateTimeOriginal] == nil)
        #expect(normalized.range(of: Data(marker.utf8)) == nil)
    }

    @Test func invalidEmptyMissingDirectoryAndNonFileInputsAreRejected() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let corrupt = directory.appendingPathComponent("corrupt.png")
        let empty = directory.appendingPathComponent("empty.jpg")
        try Data([0, 1, 2, 3]).write(to: corrupt)
        try Data().write(to: empty)
        for url in [corrupt, empty, directory.appendingPathComponent("missing.jpg"), directory,
                    try #require(URL(string: "https://example.invalid/not-a-local-file.jpg"))] {
            #expect(throws: LocalProfileAvatarError.unreadableImage) {
                _ = try LocalProfileAvatarNormalizer.normalize(fileURL: url)
            }
        }
    }

    @Test func oversizedInputIsRejectedBeforeAttemptingImageDecode() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("oversized.jpg")
        #expect(FileManager.default.createFile(atPath: url.path, contents: nil))
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(LocalProfileAvatarNormalizer.maximumInputBytes + 1))
        try handle.close()
        #expect(throws: LocalProfileAvatarError.imageTooLarge) {
            _ = try LocalProfileAvatarNormalizer.normalize(fileURL: url)
        }
    }

    @Test func cancellationStopsBeforeReadingTheSelectedFile() async throws {
        let url = URL(fileURLWithPath: "/a-file-that-is-intentionally-not-present/avatar.jpg")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try LocalProfileAvatarNormalizer.normalize(fileURL: url)
        }
        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
    }

    private struct RGB {
        let red: Int
        let green: Int
        let blue: Int

        func isClose(to other: RGB) -> Bool {
            abs(red - other.red) < 30 && abs(green - other.green) < 30 && abs(blue - other.blue) < 30
        }
    }

    private func pixel(in image: CGImage, x: Double, y: Double) throws -> RGB {
        let context = try #require(CGContext(data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let data = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let offset = Int(y * Double(image.height - 1)) * context.bytesPerRow + Int(x * Double(image.width - 1)) * 4
        return RGB(red: Int(data[offset]), green: Int(data[offset + 1]), blue: Int(data[offset + 2]))
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("LocalProfileAvatarTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func decodedImage(_ data: Data) throws -> CGImage {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        #expect(CGImageSourceGetType(source) == UTType.jpeg.identifier as CFString)
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private func imageProperties(_ data: Data) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    private func writeImage(width: Int, height: Int, to url: URL, type: UTType = .png,
                            properties: [CFString: Any] = [:], draw: ((CGContext) -> Void)? = nil) throws {
        let context = try #require(CGContext(data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.7, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        draw?(context)
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
    }
}

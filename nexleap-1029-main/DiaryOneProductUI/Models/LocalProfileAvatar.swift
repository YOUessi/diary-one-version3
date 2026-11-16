import CoreGraphics
import CoreTransferable
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Only the image explicitly selected in the system picker crosses this boundary.
/// The picker owns its temporary file; we retain normalized pixels, never its original file.
struct LocalProfilePickedAvatar: Transferable, Sendable {
    let jpegData: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            LocalProfilePickedAvatar(jpegData: try LocalProfileAvatarNormalizer.normalize(fileURL: received.file))
        }
    }
}

enum LocalProfileAvatarError: LocalizedError, Equatable, Sendable {
    case imageTooLarge, unreadableImage, couldNotPrepareImage

    var errorDescription: String? {
        switch self {
        case .imageTooLarge: return "Choose a photo smaller than 64 MB."
        case .unreadableImage: return "That photo couldn’t be opened. Choose another photo."
        case .couldNotPrepareImage: return "That photo couldn’t be prepared. Choose another photo."
        }
    }
}

enum LocalProfileAvatarNormalizer {
    static let maximumInputBytes = 64 * 1_024 * 1_024

    /// Decode only a bounded thumbnail directly from the picker file. No source property
    /// dictionaries, Photos-library queries, original-file copies, or networking are used.
    static func normalize(fileURL: URL) throws -> Data {
        try Task.checkCancellation()
        guard fileURL.isFileURL else { throw LocalProfileAvatarError.unreadableImage }
        let values: URLResourceValues
        do {
            values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        } catch {
            throw LocalProfileAvatarError.unreadableImage
        }
        guard values.isRegularFile == true, let size = values.fileSize, size > 0 else {
            throw LocalProfileAvatarError.unreadableImage
        }
        guard size <= maximumInputBytes else { throw LocalProfileAvatarError.imageTooLarge }
        try Task.checkCancellation()

        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL,
                [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: LocalProfileRules.maximumAvatarDimension,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else {
            throw LocalProfileAvatarError.unreadableImage
        }
        try Task.checkCancellation()

        let side = min(min(thumbnail.width, thumbnail.height), LocalProfileRules.maximumAvatarDimension)
        guard side > 0,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side * 4, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else {
            throw LocalProfileAvatarError.couldNotPrepareImage
        }
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        context.interpolationQuality = .high
        context.draw(thumbnail, in: CGRect(
            x: CGFloat(side - thumbnail.width) / 2,
            y: CGFloat(side - thumbnail.height) / 2,
            width: CGFloat(thumbnail.width), height: CGFloat(thumbnail.height)))
        guard let pixels = context.makeImage() else { throw LocalProfileAvatarError.couldNotPrepareImage }
        try Task.checkCancellation()

        // A fresh CGImage and fresh JPEG destination deliberately discard all source metadata.
        // Lower-quality retries enforce the byte ceiling even for unusually noisy pictures.
        for quality in [0.85, 0.65, 0.45, 0.25] {
            try Task.checkCancellation()
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
                throw LocalProfileAvatarError.couldNotPrepareImage
            }
            CGImageDestinationAddImage(destination, pixels,
                [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { throw LocalProfileAvatarError.couldNotPrepareImage }
            try Task.checkCancellation()
            if output.length <= LocalProfileRules.maximumAvatarBytes {
                return output as Data
            }
        }
        throw LocalProfileAvatarError.couldNotPrepareImage
    }
}

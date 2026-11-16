import Foundation
import AVFoundation
import AppKit
import ImageIO
import CryptoKit

struct Asset: Codable {
    let id: String, group: String, source: String, file: String, poster: String, kind: String
    let bytes: Int, sha256: String
    let duration: Double?, width: Int, height: Int, capturedAt: String?
}
struct Manifest: Codable { let version: String; let assets: [Asset] }
let args = CommandLine.arguments
guard args.count == 3 else { fatalError("Usage: swift prepare_app120_media.swift APPROVED_SOURCE_ROOT OUTPUT_BUNDLE") }
let source = URL(fileURLWithPath: args[1], isDirectory: true)
let dest = URL(fileURLWithPath: args[2], isDirectory: true)
let fm = FileManager.default
try fm.createDirectory(at: dest, withIntermediateDirectories: true)
let urls = (fm.enumerator(at: source, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])?.allObjects as? [URL] ?? [])
    .filter { ["mp4", "mov", "jpg", "jpeg", "png", "heic"].contains($0.pathExtension.lowercased()) }
    .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
var assets: [Asset] = []
var thumbnails: [(CGImage, String)] = []
for url in urls {
    let relative = String(url.path.dropFirst(source.path.count + 1))
    // Latest explicit scope: folder 1 only. Never silently broaden this allowlist.
    guard relative.components(separatedBy: "/")[0] == "1" else { continue }
    let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
    let sha = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    let id = "m" + SHA256.hash(data: Data(relative.utf8)).map { String(format: "%02x", $0) }.joined().prefix(12)
    let filename = id + "." + url.pathExtension.lowercased()
    let output = dest.appendingPathComponent(filename)
    if fm.fileExists(atPath: output.path) {
        guard try Data(contentsOf: output, options: .mappedIfSafe) == bytes else { fatalError("Existing resource changed; choose a new bundle version") }
    } else { try fm.copyItem(at: url, to: output) }
    let video = ["mp4", "mov"].contains(url.pathExtension.lowercased())
    var duration: Double?, captured: String?, width = 0, height = 0
    let thumbnail: CGImage
    if video {
        let asset = AVURLAsset(url: url)
        duration = try await asset.load(.duration).seconds
        if let track = try await asset.loadTracks(withMediaType: .video).first {
            let size = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let rect = CGRect(origin: .zero, size: size).applying(transform)
            width = Int(abs(rect.width)); height = Int(abs(rect.height))
        }
        let metadata = try await asset.load(.commonMetadata)
        if let item = metadata.first(where: { $0.commonKey == .commonKeyCreationDate }) { captured = try? await item.load(.stringValue) }
        let generator = AVAssetImageGenerator(asset: asset); generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1200, height: 1200)
        thumbnail = try await generator.image(at: CMTime(seconds: min(1, (duration ?? 1)/2), preferredTimescale: 600)).image
    } else {
        guard let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1200] as CFDictionary) else { fatalError("Cannot decode " + relative) }
        thumbnail = image
        let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any]
        width = properties?[kCGImagePropertyPixelWidth] as? Int ?? image.width
        height = properties?[kCGImagePropertyPixelHeight] as? Int ?? image.height
        let exif = properties?[kCGImagePropertyExifDictionary] as? [CFString: Any]
        captured = exif?[kCGImagePropertyExifDateTimeOriginal] as? String
    }
    let poster = id + "-poster.jpg"
    let representation = NSBitmapImageRep(cgImage: thumbnail)
    try representation.representation(using: .jpeg, properties: [.compressionFactor: 0.87])!.write(to: dest.appendingPathComponent(poster), options: .atomic)
    let components = relative.components(separatedBy: "/")
    let group = components[0] == "3" && components.count > 2 ? components[0] + "/" + components[1] : components[0]
    assets.append(Asset(id: id, group: group, source: relative, file: filename, poster: poster,
                        kind: video ? "video" : "photo", bytes: bytes.count, sha256: sha,
                        duration: duration, width: width, height: height, capturedAt: captured))
    thumbnails.append((thumbnail, "\(assets.count - 1) · \(group) · \(url.lastPathComponent)"))
}
let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
try encoder.encode(Manifest(version: "demo040-folder1-v2", assets: assets)).write(to: dest.appendingPathComponent("manifest.json"), options: .atomic)
let qa = dest.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("artifacts/APP120", isDirectory: true)
try fm.createDirectory(at: qa, withIntermediateDirectories: true)
// Contact sheets are diagnostic derivatives, never substituted for originals.
for start in stride(from: 0, to: thumbnails.count, by: 24) {
    let batch = Array(thumbnails[start..<min(start+24,thumbnails.count)])
    let rows = (batch.count+5)/6
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1200, pixelsHigh: rows*230,
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setFill(); NSRect(x: 0, y: 0, width: 1200, height: rows*230).fill()
    for (index, pair) in batch.enumerated() {
        let x = CGFloat((index%6)*200), y = CGFloat((rows-1-index/6)*230)
        let image = NSImage(cgImage: pair.0, size: NSSize(width: pair.0.width, height: pair.0.height))
        let scale = min(190 / image.size.width, 195 / image.size.height)
        image.draw(in: NSRect(x: x+(200-image.size.width*scale)/2, y: y+30,
                              width: image.size.width*scale, height: image.size.height*scale))
        (pair.1 as NSString).draw(in: NSRect(x: x+4,y: y+2,width:192,height:27), withAttributes: [.font:NSFont.systemFont(ofSize:10), .foregroundColor:NSColor.black])
    }
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: qa.appendingPathComponent("contact-\(start).png"), options:.atomic)
}
print("Prepared \(assets.count) source assets, \(assets.filter {$0.kind == "video"}.count) videos; original bytes unchanged. QA: \(qa.path)")

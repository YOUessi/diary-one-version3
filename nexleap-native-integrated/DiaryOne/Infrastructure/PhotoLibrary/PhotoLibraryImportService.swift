import AVFoundation
import CoreTransferable
import CryptoKit
import Foundation
import ImageIO
import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

private enum TransferredFileCopy {
    static func make(of source: URL, fallbackExtension: String) throws -> URL {
        let ext = source.pathExtension.isEmpty ? fallbackExtension : source.pathExtension.lowercased()
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("diary-one-transfer-\(UUID().uuidString).\(ext)")
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }
}

private struct ImportedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            ImportedMovie(url: try TransferredFileCopy.make(of: received.file, fallbackExtension: "mov"))
        }
    }
}

private struct ImportedImage: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            ImportedImage(url: try TransferredFileCopy.make(of: received.file, fallbackExtension: "jpg"))
        }
    }
}

enum PhotoLibraryImportError: LocalizedError {
    case emptySelection
    case selectionLimit(Int)
    case unsupportedItem(Int)
    case transferFailed(index: Int, message: String)
    case invalidLocalFile(Int)

    var errorDescription: String? {
        switch self {
        case .emptySelection:
            return "Choose at least one photo or video."
        case let .selectionLimit(limit):
            return "Choose no more than \(limit) items for one import."
        case let .unsupportedItem(index):
            return "Item \(index) is not a supported photo or video."
        case let .transferFailed(index, message):
            return "Item \(index) could not be imported. If it is stored in iCloud, check the connection and try again. \(message)"
        case let .invalidLocalFile(index):
            return "Item \(index) is not a readable image or video file. No items from this selection were saved."
        }
    }
}

struct PhotoLibraryImportService: Sendable {
    static let maximumItemCount = 150

    /// Receives only URLs explicitly returned by the system Files picker. No directory
    /// enumeration, Photos lookup, generation, networking or upload is performed.
    func importFiles(
        _ urls: [URL],
        into store: FileRawAssetStore,
        progress: (@Sendable (RawAssetImportProgress) async -> Void)? = nil
    ) async throws -> RawAssetImportReceipt {
        guard !urls.isEmpty else { throw PhotoLibraryImportError.emptySelection }
        guard urls.count <= Self.maximumItemCount else {
            throw PhotoLibraryImportError.selectionLimit(Self.maximumItemCount)
        }
        let workspace = try await store.beginImport()
        do {
            var prepared: [PreparedRawAsset] = []
            for (index, url) in urls.enumerated() {
                try Task.checkCancellation()
                await progress?(.init(completed: index, total: urls.count, phase: "Importing \(index + 1) of \(urls.count)"))
                prepared.append(try await prepareLocalFile(url, selectionOrder: index, workspace: workspace))
            }
            try Task.checkCancellation()
            await progress?(.init(completed: urls.count, total: urls.count, phase: "Saving your selection"))
            try Task.checkCancellation()
            #if DIARY_ONE_INTERNAL
            try V4ImportCommitBridge.stageIfEnabled(prepared, workspace: workspace)
            #endif
            return try await store.commitImport(prepared, from: workspace)
        } catch {
            await store.cancelImport(workspace)
            throw error
        }
    }

    private func prepareLocalFile(
        _ selectedURL: URL,
        selectionOrder: Int,
        workspace: RawAssetImportWorkspace
    ) async throws -> PreparedRawAsset {
        guard selectedURL.isFileURL else {
            throw PhotoLibraryImportError.invalidLocalFile(selectionOrder + 1)
        }
        let scoped = selectedURL.startAccessingSecurityScopedResource()
        defer { if scoped { selectedURL.stopAccessingSecurityScopedResource() } }
        // Check the selected path before a coordinator can resolve an alias.
        let selectedValues = try selectedURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        guard selectedValues.isSymbolicLink != true, selectedValues.isDirectory != true else {
            throw PhotoLibraryImportError.invalidLocalFile(selectionOrder + 1)
        }
        let id = UUID()
        let ext = safeExtension(selectedURL.pathExtension, fallback: "media")
        let filename = "\(id.uuidString).\(ext)"
        let destination = workspace.directory.appendingPathComponent(filename)
        var copyError: Error?
        var coordinationError: NSError?
        // File providers (including iCloud Drive) materialize just this selection.
        // Copy, never move, so the external original remains unchanged.
        NSFileCoordinator().coordinate(readingItemAt: selectedURL, options: [], error: &coordinationError) { readableURL in
            do {
                let values = try readableURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard values.isRegularFile == true, values.isSymbolicLink != true else {
                    throw PhotoLibraryImportError.invalidLocalFile(selectionOrder + 1)
                }
                try FileManager.default.copyItem(at: readableURL, to: destination)
            } catch { copyError = error }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
        try Task.checkCancellation()

        let metadata: MediaMetadata
        let kind: RawMediaKind
        if let image = CGImageSourceCreateWithURL(destination as CFURL, nil),
           CGImageSourceGetCount(image) > 0,
           CGImageSourceGetStatus(image) == .statusComplete {
            kind = .photo
            metadata = imageMetadata(url: destination)
        } else {
            kind = .video
            metadata = await videoMetadata(url: destination)
            guard let duration = metadata.durationSeconds, duration > 0 else {
                throw PhotoLibraryImportError.invalidLocalFile(selectionOrder + 1)
            }
        }
        guard let width = metadata.pixelWidth, let height = metadata.pixelHeight,
              width > 0, height > 0 else {
            throw PhotoLibraryImportError.invalidLocalFile(selectionOrder + 1)
        }
        let importedAt = Date()
        let capturedAt = metadata.capture?.date ?? importedAt
        let timeZone = metadata.capture?.timeZone ?? .current
        return PreparedRawAsset(
            id: id, source: .localFileTest, kind: kind, importedAt: importedAt,
            capturedAt: capturedAt,
            captureTimeTrust: metadata.capture == nil ? .importFallback : .embeddedMetadata,
            captureTimeZoneIdentifier: timeZone.identifier,
            captureUTCOffsetMinutes: timeZone.secondsFromGMT(for: capturedAt) / 60,
            captureTimeZoneSource: metadata.capture?.timeZone == nil ? .importDeviceFallback : .embeddedOffset,
            sourceAssetIdentifier: nil, location: metadata.location,
            localDay: LocalDay(date: capturedAt, timeZone: timeZone),
            durationSeconds: metadata.durationSeconds, pixelWidth: width, pixelHeight: height,
            fileSizeBytes: try fileSize(destination), contentSHA256: try sha256(destination),
            selectionOrder: selectionOrder, stagedFilename: filename
        )
    }

    func importItems(
        _ items: [PhotosPickerItem],
        into store: FileRawAssetStore,
        progress: (@Sendable (RawAssetImportProgress) async -> Void)? = nil
    ) async throws -> RawAssetImportReceipt {
        guard !items.isEmpty else { throw PhotoLibraryImportError.emptySelection }
        guard items.count <= Self.maximumItemCount else {
            throw PhotoLibraryImportError.selectionLimit(Self.maximumItemCount)
        }

        let workspace = try await store.beginImport()
        var prepared: [PreparedRawAsset] = []
        prepared.reserveCapacity(items.count)
        await progress?(.init(completed: 0, total: items.count, phase: "Preparing your selection"))

        do {
            for (offset, item) in items.enumerated() {
                try Task.checkCancellation()
                await progress?(.init(
                    completed: offset,
                    total: items.count,
                    phase: "Importing \(offset + 1) of \(items.count)"
                ))
                do {
                    prepared.append(
                        try await prepare(
                            item: item,
                            selectionOrder: offset,
                            workspace: workspace
                        )
                    )
                } catch is CancellationError {
                    throw CancellationError()
                } catch let error as PhotoLibraryImportError {
                    throw error
                } catch {
                    throw PhotoLibraryImportError.transferFailed(
                        index: offset + 1,
                        message: error.localizedDescription
                    )
                }
                await progress?(.init(
                    completed: offset + 1,
                    total: items.count,
                    phase: "Imported \(offset + 1) of \(items.count)"
                ))
            }

            try Task.checkCancellation()
            await progress?(.init(completed: items.count, total: items.count, phase: "Saving your day"))
            try Task.checkCancellation()
            #if DIARY_ONE_INTERNAL
            try V4ImportCommitBridge.stageIfEnabled(prepared, workspace: workspace)
            #endif
            return try await store.commitImport(prepared, from: workspace)
        } catch {
            await store.cancelImport(workspace)
            throw error
        }
    }

    private func prepare(
        item: PhotosPickerItem,
        selectionOrder: Int,
        workspace: RawAssetImportWorkspace
    ) async throws -> PreparedRawAsset {
        let isMovie = item.supportedContentTypes.contains { $0.conforms(to: .movie) }
        let isImage = item.supportedContentTypes.contains { $0.conforms(to: .image) }
        let transferredURL: URL
        let kind: RawMediaKind

        if isMovie {
            guard let movie = try await item.loadTransferable(type: ImportedMovie.self) else {
                throw PhotoLibraryImportError.unsupportedItem(selectionOrder + 1)
            }
            transferredURL = movie.url
            kind = .video
        } else if isImage {
            guard let image = try await item.loadTransferable(type: ImportedImage.self) else {
                throw PhotoLibraryImportError.unsupportedItem(selectionOrder + 1)
            }
            transferredURL = image.url
            kind = .photo
        } else {
            throw PhotoLibraryImportError.unsupportedItem(selectionOrder + 1)
        }
        defer { try? FileManager.default.removeItem(at: transferredURL) }

        let ext = safeExtension(
            transferredURL.pathExtension,
            fallback: kind == .video ? "mov" : "jpg"
        )
        let id = UUID()
        let filename = "\(id.uuidString).\(ext)"
        let destination = workspace.directory.appendingPathComponent(filename)
        try moveOrCopy(from: transferredURL, to: destination)

        let importedAt = Date()
        let metadata: MediaMetadata
        switch kind {
        case .photo:
            metadata = imageMetadata(url: destination)
        case .video:
            metadata = await videoMetadata(url: destination)
        }
        let libraryMetadata = photoLibraryMetadata(for: item)
        let capturedAt = libraryMetadata?.creationDate ?? metadata.capture?.date ?? importedAt
        let acceptedEmbeddedTimeZone = Self.pairedEmbeddedTimeZone(
            libraryDate: libraryMetadata?.creationDate,
            embeddedDate: metadata.capture?.date,
            embeddedTimeZone: metadata.capture?.timeZone
        )
        let timeZone = acceptedEmbeddedTimeZone ?? TimeZone.current
        let captureTimeTrust: CaptureTimeTrust
        if libraryMetadata?.creationDate != nil {
            captureTimeTrust = .photoLibraryAsset
        } else if metadata.capture != nil {
            captureTimeTrust = .embeddedMetadata
        } else {
            captureTimeTrust = .importFallback
        }
        let timeZoneSource: CaptureTimeZoneSource = acceptedEmbeddedTimeZone == nil
            ? .importDeviceFallback
            : .embeddedOffset

        return PreparedRawAsset(
            id: id,
            source: .photoLibraryTest,
            kind: kind,
            importedAt: importedAt,
            capturedAt: capturedAt,
            captureTimeTrust: captureTimeTrust,
            captureTimeZoneIdentifier: timeZone.identifier,
            captureUTCOffsetMinutes: timeZone.secondsFromGMT(for: capturedAt) / 60,
            captureTimeZoneSource: timeZoneSource,
            sourceAssetIdentifier: libraryMetadata?.localIdentifier,
            // Photos picker options can deliberately strip location. Do not
            // reintroduce it through PHAsset even when library access exists.
            location: metadata.location,
            localDay: LocalDay(date: capturedAt, timeZone: timeZone),
            durationSeconds: metadata.durationSeconds,
            pixelWidth: metadata.pixelWidth,
            pixelHeight: metadata.pixelHeight,
            fileSizeBytes: try fileSize(destination),
            contentSHA256: try sha256(destination),
            selectionOrder: selectionOrder,
            stagedFilename: filename
        )
    }

    private struct MediaMetadata {
        let capture: EmbeddedCaptureTime?
        let location: RawAssetLocation?
        let durationSeconds: Double?
        let pixelWidth: Int?
        let pixelHeight: Int?
    }

    struct EmbeddedCaptureTime: Equatable, Sendable {
        let date: Date
        let timeZone: TimeZone?
    }

    /// EXIF commonly has whole-second precision. Permit at most one second of
    /// representation precision difference, not a different user-edited instant.
    static func pairedEmbeddedTimeZone(
        libraryDate: Date?, embeddedDate: Date?, embeddedTimeZone: TimeZone?
    ) -> TimeZone? {
        guard let embeddedDate, let embeddedTimeZone else { return nil }
        guard let libraryDate else { return embeddedTimeZone }
        guard abs(libraryDate.timeIntervalSince(embeddedDate)) <= 1 else { return nil }
        return embeddedTimeZone
    }

    private struct PhotoLibraryMetadata {
        let localIdentifier: String
        let creationDate: Date?
    }

    private func imageMetadata(url: URL) -> MediaMetadata {
        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else {
            return MediaMetadata(capture: nil, location: nil, durationSeconds: nil, pixelWidth: nil, pixelHeight: nil)
        }

        let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue
        let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue
        return MediaMetadata(
            capture: imageCaptureTime(properties),
            location: imageLocation(properties),
            durationSeconds: nil,
            pixelWidth: width,
            pixelHeight: height
        )
    }

    /// Only the original exposure time is capture evidence. Digitization and
    /// TIFF modification times may describe scanning/editing instead. Retain
    /// those bytes in the original file, but never promote them to chronology.
    /// Internal visibility allows tests to bypass ImageIO writer normalization.
    func imageCaptureTime(_ properties: [CFString: Any]) -> EmbeddedCaptureTime? {
        guard let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let original = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        return parseImageDate(original, utcOffset: exif[kCGImagePropertyExifOffsetTimeOriginal] as? String)
    }

    private func videoMetadata(url: URL) async -> MediaMetadata {
        let asset = AVURLAsset(url: url)
        var durationSeconds: Double?
        var capture: EmbeddedCaptureTime?
        var location: RawAssetLocation?
        var width: Int?
        var height: Int?

        if let duration = try? await asset.load(.duration), duration.seconds.isFinite {
            durationSeconds = max(0, duration.seconds)
        }
        let metadata = (try? await asset.load(.metadata)) ?? []
        let commonMetadata = (try? await asset.load(.commonMetadata)) ?? []
        let creationItems = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .quickTimeMetadataCreationDate)
            + AVMetadataItem.metadataItems(from: commonMetadata, filteredByIdentifier: .commonIdentifierCreationDate)
        for creation in creationItems {
            let rawValue = try? await creation.load(.stringValue)
            let dateValue = try? await creation.load(.dateValue)
            if let decoded = decodedVideoCapture(dateValue: dateValue, stringValue: rawValue) {
                capture = decoded
                break
            }
        }
        do {
            let locationItems = AVMetadataItem.metadataItems(
                from: metadata,
                filteredByIdentifier: .quickTimeMetadataLocationISO6709
            )
            if let locationItem = locationItems.first,
               let rawLocation = try? await locationItem.load(.stringValue) {
                location = parseISO6709Location(rawLocation)
            }
        }
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let size = try? await track.load(.naturalSize),
           let transform = try? await track.load(.preferredTransform) {
            let transformed = size.applying(transform)
            width = Int(abs(transformed.width).rounded())
            height = Int(abs(transformed.height).rounded())
        }
        return MediaMetadata(
            capture: capture,
            location: location,
            durationSeconds: durationSeconds,
            pixelWidth: width,
            pixelHeight: height
        )
    }

    /// Some QuickTime creation-date items are UTF-8 ISO-8601 strings and expose
    /// no dateValue. An explicit offset is required before parsing that string
    /// as an absolute instant. Never invent the recording zone from this phone.
    func decodedVideoCapture(dateValue: Date?, stringValue: String?) -> EmbeddedCaptureTime? {
        if let raw = stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
           let zone = timeZoneFromISO8601(raw) {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var decoded = formatter.date(from: raw)
            if decoded == nil {
                formatter.formatOptions = [.withInternetDateTime]
                decoded = formatter.date(from: raw)
            }
            if let decoded {
                let pairedZone = Self.pairedEmbeddedTimeZone(
                    libraryDate: dateValue, embeddedDate: decoded, embeddedTimeZone: zone)
                return EmbeddedCaptureTime(date: dateValue ?? decoded, timeZone: pairedZone)
            }
        }
        guard let dateValue else { return nil }
        return EmbeddedCaptureTime(date: dateValue, timeZone: nil)
    }

    private func parseImageDate(_ value: String, utcOffset: String?) -> EmbeddedCaptureTime? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.isLenient = false
        let embeddedTimeZone = utcOffset.flatMap(timeZoneFromOffset)
        formatter.timeZone = embeddedTimeZone ?? .current
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        guard let date = formatter.date(from: value), formatter.string(from: date) == value else { return nil }
        return EmbeddedCaptureTime(date: date, timeZone: embeddedTimeZone)
    }

    private func photoLibraryMetadata(for item: PhotosPickerItem) -> PhotoLibraryMetadata? {
        guard let identifier = item.itemIdentifier else { return nil }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return nil }
        guard let asset = PHAsset.fetchAssets(
            withLocalIdentifiers: [identifier],
            options: nil
        ).firstObject else { return nil }
        return PhotoLibraryMetadata(
            localIdentifier: identifier,
            creationDate: asset.creationDate
        )
    }

    // Internal visibility enables invalid-dictionary tests without asking
    // ImageIO's writer to preserve values that it silently normalizes.
    func imageLocation(_ properties: [CFString: Any]) -> RawAssetLocation? {
        guard let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any],
              let latitudeNumber = gps[kCGImagePropertyGPSLatitude] as? NSNumber,
              let longitudeNumber = gps[kCGImagePropertyGPSLongitude] as? NSNumber else {
            return nil
        }
        guard let latitudeRef = (gps[kCGImagePropertyGPSLatitudeRef] as? String)?.uppercased(),
              let longitudeRef = (gps[kCGImagePropertyGPSLongitudeRef] as? String)?.uppercased(),
              ["N", "S"].contains(latitudeRef), ["E", "W"].contains(longitudeRef),
              (0...90).contains(latitudeNumber.doubleValue),
              (0...180).contains(longitudeNumber.doubleValue) else { return nil }
        let latitude = latitudeNumber.doubleValue * (latitudeRef == "S" ? -1 : 1)
        let longitude = longitudeNumber.doubleValue * (longitudeRef == "W" ? -1 : 1)
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        var altitude: Double?
        if let rawAltitude = (gps[kCGImagePropertyGPSAltitude] as? NSNumber)?.doubleValue,
           rawAltitude.isFinite, rawAltitude >= 0,
           let altitudeRef = (gps[kCGImagePropertyGPSAltitudeRef] as? NSNumber)?.intValue,
           altitudeRef == 0 || altitudeRef == 1 {
            altitude = altitudeRef == 1 ? -rawAltitude : rawAltitude
        }
        let datum = (gps[kCGImagePropertyGPSMapDatum] as? String)?
            .uppercased().replacingOccurrences(of: "-", with: "").replacingOccurrences(of: " ", with: "")
        let rawAccuracy = (gps[kCGImagePropertyGPSHPositioningError] as? NSNumber)?.doubleValue
        let accuracy = rawAccuracy.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        return RawAssetLocation(
            latitude: latitude,
            longitude: longitude,
            altitudeMeters: altitude,
            horizontalAccuracyMeters: accuracy,
            source: .embeddedMetadata,
            coordinateSystem: datum == "WGS84" ? "WGS84" : "UNKNOWN"
        )
    }

    private func parseISO6709Location(_ value: String) -> RawAssetLocation? {
        let pattern = #"^([+-][0-9]+(?:\.[0-9]+)?)([+-][0-9]+(?:\.[0-9]+)?)([+-][0-9]+(?:\.[0-9]+)?)?/?$"#
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(
                in: value,
                range: NSRange(value.startIndex..., in: value)
              ),
              match.numberOfRanges >= 3,
              let latitudeRange = Range(match.range(at: 1), in: value),
              let longitudeRange = Range(match.range(at: 2), in: value),
              let latitude = Double(value[latitudeRange]),
              let longitude = Double(value[longitudeRange]),
              (-90...90).contains(latitude),
              (-180...180).contains(longitude) else { return nil }
        var altitude: Double?
        if match.numberOfRanges > 3,
           match.range(at: 3).location != NSNotFound,
           let altitudeRange = Range(match.range(at: 3), in: value) {
            altitude = Double(value[altitudeRange])
        }
        return RawAssetLocation(
            latitude: latitude,
            longitude: longitude,
            altitudeMeters: altitude,
            horizontalAccuracyMeters: nil,
            source: .embeddedMetadata
        )
    }

    private func timeZoneFromISO8601(_ value: String) -> TimeZone? {
        if value.hasSuffix("Z") { return TimeZone(secondsFromGMT: 0) }
        let pattern = #"([+-][0-9]{2}):?([0-9]{2})(?::?[0-9]{2})?$"#
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(
                in: value,
                range: NSRange(value.startIndex..., in: value)
              ),
              let signRange = Range(match.range(at: 1), in: value),
              let minuteRange = Range(match.range(at: 2), in: value) else { return nil }
        return timeZoneFromOffset("\(value[signRange]):\(value[minuteRange])")
    }

    private func timeZoneFromOffset(_ value: String) -> TimeZone? {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count == 6,
              let sign = normalized.first,
              sign == "+" || sign == "-",
              normalized[normalized.index(normalized.startIndex, offsetBy: 3)] == ":",
              let hours = Int(normalized.dropFirst().prefix(2)),
              let minutes = Int(normalized.suffix(2)),
              hours <= 23,
              minutes <= 59 else { return nil }
        let direction = sign == "-" ? -1 : 1
        return TimeZone(secondsFromGMT: direction * (hours * 3_600 + minutes * 60))
    }

    private func moveOrCopy(from source: URL, to destination: URL) throws {
        do {
            try FileManager.default.moveItem(at: source, to: destination)
        } catch {
            try FileManager.default.copyItem(at: source, to: destination)
        }
    }

    private func safeExtension(_ value: String, fallback: String) -> String {
        let normalized = value.lowercased().filter { $0.isLetter || $0.isNumber }
        return normalized.isEmpty ? fallback : String(normalized.prefix(10))
    }

    private func fileSize(_ url: URL) throws -> Int64 {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values.fileSize else { throw CocoaError(.fileReadUnknown) }
        return Int64(size)
    }

    private func sha256(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            try Task.checkCancellation()
            let data = try handle.read(upToCount: 1_048_576) ?? Data()
            guard !data.isEmpty else { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

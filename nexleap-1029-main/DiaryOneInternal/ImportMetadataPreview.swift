import Foundation

/// Local integration seam, NOT the accepted R2/X02 wire payload. No transport,
/// API endpoint, Photos-library identifier or local file path is exposed here.
/// Backend/algorithm must acknowledge a version before any network use.
struct ImportMetadataPreview: Encodable, Sendable {
    static let contractID = "nexleap.import-metadata.draft.v1"
    let assetID: UUID
    let source: RawAssetSource
    let selectionOrder: Int
    let importedAt: Date
    let capture: Capture
    let location: RawAssetLocation?
    let kind: RawMediaKind
    let durationSeconds: Double?
    let pixelWidth: Int?
    let pixelHeight: Int?
    let originalSHA256: String
    let originalBytes: Int64

    struct Capture: Encodable, Sendable {
        /// Nil when only an import-time fallback or unzoned EXIF wall time exists.
        let instantUTC: Date?
        /// Original civil wall time is useful even when a true offset is absent.
        let localDateTime: String?
        let utcOffsetMinutes: Int?
        let source: CaptureTimeTrust
        let timeZoneSource: CaptureTimeZoneSource?
    }

    init(asset: RawAsset) {
        assetID = asset.id
        source = asset.source
        selectionOrder = asset.selectionOrder
        importedAt = asset.importedAt
        location = asset.location
        kind = asset.kind
        durationSeconds = asset.durationSeconds
        pixelWidth = asset.pixelWidth
        pixelHeight = asset.pixelHeight
        originalSHA256 = asset.contentSHA256
        originalBytes = asset.fileSizeBytes

        let hasCapturedTime = asset.captureTimeTrust != .importFallback
        let validOffset = (-14 * 60...14 * 60).contains(asset.captureUTCOffsetMinutes)
        // Photos may contain a user-adjusted creation date. The current ledger
        // has no independent proof that it matches the file's original offset.
        let hasOriginalOffset = asset.captureTimeTrust == .embeddedMetadata &&
            asset.captureTimeZoneSource == .embeddedOffset && validOffset
        let hasAbsoluteTime = asset.captureTimeTrust == .photoLibraryAsset ||
            (asset.captureTimeTrust == .embeddedMetadata && hasOriginalOffset)
        // Unzoned EXIF was parsed using the stored fallback offset. Recover its
        // civil value, but never claim that inferred UTC instant is camera truth.
        let canRecoverWallTime = hasCapturedTime && validOffset &&
            asset.captureTimeTrust == .embeddedMetadata &&
            (asset.kind == .photo || hasOriginalOffset)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: validOffset ? asset.captureUTCOffsetMinutes * 60 : 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        capture = Capture(
            instantUTC: hasAbsoluteTime ? asset.capturedAt : nil,
            localDateTime: canRecoverWallTime ? formatter.string(from: asset.capturedAt) : nil,
            utcOffsetMinutes: hasOriginalOffset ? asset.captureUTCOffsetMinutes : nil,
            source: asset.captureTimeTrust,
            timeZoneSource: asset.captureTimeZoneSource)
    }

    var hasCapturedTime: Bool { capture.source != .importFallback }
    var hasLocation: Bool { location != nil }

    /// For a local fixture/contract review only. Explicit nulls mean unknown;
    /// selection order is not a claim about actual capture chronology.
    func encodedDraft() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try encoder.encode(self)
    }

    private enum CodingKeys: String, CodingKey {
        case contractID, integrationStatus, assetID, source, selectionOrder, importedAt
        case capture, location, coordinateSystem, kind, durationSeconds, pixelWidth, pixelHeight
        case originalSHA256, originalBytes
    }
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.contractID, forKey: .contractID)
        try c.encode("not_integrated", forKey: .integrationStatus)
        try c.encode(assetID, forKey: .assetID)
        try c.encode(source, forKey: .source)
        try c.encode(selectionOrder, forKey: .selectionOrder)
        try c.encode(importedAt, forKey: .importedAt)
        try c.encode(capture, forKey: .capture)
        try c.encode(location, forKey: .location)
        // The legacy location record retains coordinates, but not an explicit
        // geodetic datum. Do not label every imported file WGS84 by assumption.
        // A future accepted contract must verify/map the original datum first.
        try c.encodeNil(forKey: .coordinateSystem)
        try c.encode(kind, forKey: .kind)
        try c.encode(durationSeconds, forKey: .durationSeconds)
        try c.encode(pixelWidth, forKey: .pixelWidth)
        try c.encode(pixelHeight, forKey: .pixelHeight)
        try c.encode(originalSHA256, forKey: .originalSHA256)
        try c.encode(originalBytes, forKey: .originalBytes)
    }
}

extension ImportMetadataPreview.Capture {
    private enum CodingKeys: String, CodingKey {
        case instantUTC, localDateTime, utcOffsetMinutes, source, timeZoneSource
    }
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(instantUTC, forKey: .instantUTC)
        try c.encode(localDateTime, forKey: .localDateTime)
        try c.encode(utcOffsetMinutes, forKey: .utcOffsetMinutes)
        try c.encode(source, forKey: .source)
        try c.encode(timeZoneSource, forKey: .timeZoneSource)
    }
}

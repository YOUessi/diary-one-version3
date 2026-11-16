import Foundation

enum RawAssetSource: String, Codable, CaseIterable, Sendable {
    case photoLibraryTest = "PHOTO_LIBRARY_TEST"
    /// Explicit Files-picker selection. Never impersonates a Photos or hardware source.
    /// Existing research/cloud profiles intentionally do not accept this source.
    case localFileTest = "LOCAL_FILE_TEST"
    case diaryOneAuto = "DIARY_ONE_AUTO"
    case diaryOneManual = "DIARY_ONE_MANUAL"
}

enum RawMediaKind: String, Codable, CaseIterable, Sendable {
    case photo = "PHOTO"
    case video = "VIDEO"
}

enum CaptureTimeTrust: String, Codable, Sendable {
    case photoLibraryAsset = "PHOTO_LIBRARY_ASSET"
    case embeddedMetadata = "EMBEDDED_METADATA"
    case importFallback = "IMPORT_TIME_FALLBACK"
}

enum CaptureTimeZoneSource: String, Codable, Sendable {
    case embeddedOffset = "EMBEDDED_OFFSET"
    case locationDerived = "LOCATION_DERIVED"
    case importDeviceFallback = "IMPORT_DEVICE_FALLBACK"
    case unavailable = "UNAVAILABLE"
}

enum RawAssetLocationSource: String, Codable, Sendable {
    case photoLibraryAsset = "PHOTO_LIBRARY_ASSET"
    case embeddedMetadata = "EMBEDDED_METADATA"
}

struct RawAssetLocation: Codable, Hashable, Sendable {
    let latitude: Double
    let longitude: Double
    let altitudeMeters: Double?
    let horizontalAccuracyMeters: Double?
    let source: RawAssetLocationSource
    /// Recorded datum only. Legacy/imported coordinates stay unknown otherwise.
    var coordinateSystem: String? = nil
}

struct RawAsset: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let source: RawAssetSource
    let kind: RawMediaKind
    let importedAt: Date
    let capturedAt: Date
    let captureTimeTrust: CaptureTimeTrust
    let captureTimeZoneIdentifier: String
    let captureUTCOffsetMinutes: Int
    let captureTimeZoneSource: CaptureTimeZoneSource?
    let sourceAssetIdentifier: String?
    let location: RawAssetLocation?
    let localDay: LocalDay
    let durationSeconds: Double?
    let pixelWidth: Int?
    let pixelHeight: Int?
    let fileSizeBytes: Int64
    let contentSHA256: String
    let selectionOrder: Int
    var relativeMediaPath: String

    init(
        id: UUID,
        source: RawAssetSource,
        kind: RawMediaKind,
        importedAt: Date,
        capturedAt: Date,
        captureTimeTrust: CaptureTimeTrust,
        captureTimeZoneIdentifier: String,
        captureUTCOffsetMinutes: Int,
        captureTimeZoneSource: CaptureTimeZoneSource? = nil,
        sourceAssetIdentifier: String? = nil,
        location: RawAssetLocation? = nil,
        localDay: LocalDay,
        durationSeconds: Double?,
        pixelWidth: Int?,
        pixelHeight: Int?,
        fileSizeBytes: Int64,
        contentSHA256: String,
        selectionOrder: Int,
        relativeMediaPath: String
    ) {
        self.id = id
        self.source = source
        self.kind = kind
        self.importedAt = importedAt
        self.capturedAt = capturedAt
        self.captureTimeTrust = captureTimeTrust
        self.captureTimeZoneIdentifier = captureTimeZoneIdentifier
        self.captureUTCOffsetMinutes = captureUTCOffsetMinutes
        self.captureTimeZoneSource = captureTimeZoneSource
        self.sourceAssetIdentifier = sourceAssetIdentifier
        self.location = location
        self.localDay = localDay
        self.durationSeconds = durationSeconds
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.fileSizeBytes = fileSizeBytes
        self.contentSHA256 = contentSHA256
        self.selectionOrder = selectionOrder
        self.relativeMediaPath = relativeMediaPath
    }
}

struct RawAssetLedgerSnapshot: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 2

    var schemaVersion: Int
    var updatedAt: Date
    var assets: [RawAsset]

    static var empty: RawAssetLedgerSnapshot {
        RawAssetLedgerSnapshot(
            schemaVersion: currentSchemaVersion,
            updatedAt: Date(timeIntervalSince1970: 0),
            assets: []
        )
    }
}

struct DayAssetSummary: Identifiable, Hashable, Sendable {
    let day: LocalDay
    let assets: [RawAsset]

    var id: LocalDay { day }
    var photoCount: Int { assets.filter { $0.kind == .photo }.count }
    var videoCount: Int { assets.filter { $0.kind == .video }.count }

    var earliestCapture: Date? {
        assets.map(\.capturedAt).min()
    }

    var latestCapture: Date? {
        assets.map(\.capturedAt).max()
    }

    var totalBytes: Int64 {
        assets.reduce(0) { $0 + $1.fileSizeBytes }
    }
}

struct RawAssetImportProgress: Equatable, Sendable {
    static let idle = RawAssetImportProgress(completed: 0, total: 0, phase: "")

    let completed: Int
    let total: Int
    let phase: String

    var fraction: Double {
        guard total > 0 else { return 0 }
        return min(max(Double(completed) / Double(total), 0), 1)
    }
}

struct RawAssetImportReceipt: Equatable, Sendable {
    let importedAssets: [RawAsset]
    let duplicateCount: Int

    var affectedDays: [LocalDay] {
        Array(Set(importedAssets.map(\.localDay))).sorted()
    }
}

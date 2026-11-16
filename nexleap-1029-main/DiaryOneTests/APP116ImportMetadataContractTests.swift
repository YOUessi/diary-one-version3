import Foundation
import Testing
@testable import DiaryOneInternal

struct APP116ImportMetadataContractTests {
    @Test func missingMetadataDoesNotBecomeCaptureTimeOrCurrentLocation() throws {
        let preview = ImportMetadataPreview(asset: fixture(trust: .importFallback, zone: .importDeviceFallback))
        #expect(preview.capture.instantUTC == nil)
        #expect(preview.capture.localDateTime == nil)
        #expect(preview.capture.utcOffsetMinutes == nil)
        #expect(preview.location == nil)
        #expect(!preview.hasCapturedTime)
        let object = try #require(JSONSerialization.jsonObject(with: preview.encodedDraft()) as? [String: Any])
        let capture = try #require(object["capture"] as? [String: Any])
        #expect(capture["instant_utc"] is NSNull)
        #expect(object["location"] is NSNull)
        #expect(object["integration_status"] as? String == "not_integrated")
        let text = String(decoding: try preview.encodedDraft(), as: UTF8.self)
        #expect(!text.contains("private-user-library-id"))
        #expect(!text.contains("private/source.mov"))
    }

    @Test func unzonedEXIFPreservesWallTimeButDoesNotInventUTC() {
        let preview = ImportMetadataPreview(asset: fixture(trust: .embeddedMetadata, zone: .importDeviceFallback, kind: .photo))
        #expect(preview.capture.localDateTime == "2026-08-16T08:00:00")
        #expect(preview.capture.instantUTC == nil)
        #expect(preview.capture.utcOffsetMinutes == nil)
        #expect(preview.hasCapturedTime)
    }

    @Test func unzonedVideoDoesNotInventOriginalWallTime() {
        let preview = ImportMetadataPreview(asset: fixture(trust: .embeddedMetadata, zone: .importDeviceFallback))
        #expect(preview.capture.localDateTime == nil)
        #expect(preview.capture.instantUTC == nil)
        #expect(preview.capture.utcOffsetMinutes == nil)
    }

    @Test func invalidOffsetCannotOverflowOrBecomeOriginalTime() {
        let preview = ImportMetadataPreview(asset: fixture(trust: .embeddedMetadata, zone: .embeddedOffset, offset: .max))
        #expect(preview.capture.localDateTime == nil)
        #expect(preview.capture.instantUTC == nil)
        #expect(preview.capture.utcOffsetMinutes == nil)
    }

    @Test func originalOffsetAndPhotoLibraryInstantAreDistinct() {
        let exif = ImportMetadataPreview(asset: fixture(trust: .embeddedMetadata, zone: .embeddedOffset))
        #expect(exif.capture.instantUTC != nil)
        #expect(exif.capture.utcOffsetMinutes == 480)
        let library = ImportMetadataPreview(asset: fixture(trust: .photoLibraryAsset, zone: .importDeviceFallback))
        #expect(library.capture.instantUTC != nil)
        #expect(library.capture.localDateTime == nil)
        #expect(library.capture.utcOffsetMinutes == nil)
        let possiblyAdjusted = ImportMetadataPreview(asset: fixture(trust: .photoLibraryAsset, zone: .embeddedOffset))
        #expect(possiblyAdjusted.capture.instantUTC != nil)
        #expect(possiblyAdjusted.capture.localDateTime == nil)
        #expect(possiblyAdjusted.capture.utcOffsetMinutes == nil)
    }

    @Test func coordinatesAreRetainedWithoutInventingAnUnrecordedDatum() throws {
        let location = RawAssetLocation(latitude: 31.23, longitude: 121.47,
            altitudeMeters: nil, horizontalAccuracyMeters: nil, source: .embeddedMetadata)
        let preview = ImportMetadataPreview(asset: fixture(trust: .embeddedMetadata,
            zone: .embeddedOffset, location: location))
        let object = try #require(JSONSerialization.jsonObject(with: preview.encodedDraft()) as? [String: Any])
        let coordinates = try #require(object["location"] as? [String: Any])
        #expect(coordinates["latitude"] as? Double == 31.23)
        #expect(coordinates["longitude"] as? Double == 121.47)
        #expect(object["coordinate_system"] is NSNull)
        #expect(preview.hasLocation)
    }

    private func fixture(trust: CaptureTimeTrust, zone: CaptureTimeZoneSource,
                         kind: RawMediaKind = .video, offset: Int = 480,
                         location: RawAssetLocation? = nil) -> RawAsset {
        let date = ISO8601DateFormatter().date(from: "2026-08-16T00:00:00Z")!
        return RawAsset(id: UUID(), source: .photoLibraryTest, kind: kind,
            importedAt: date.addingTimeInterval(86400), capturedAt: date, captureTimeTrust: trust,
            captureTimeZoneIdentifier: "Asia/Shanghai", captureUTCOffsetMinutes: offset,
            captureTimeZoneSource: zone, sourceAssetIdentifier: "private-user-library-id", location: location,
            localDay: LocalDay(date: date, timeZone: TimeZone(identifier: "Asia/Shanghai")!),
            durationSeconds: 15, pixelWidth: 1440, pixelHeight: 2560, fileSizeBytes: 100,
            contentSHA256: String(repeating: "a", count: 64), selectionOrder: 0,
            relativeMediaPath: "private/source.mov")
    }
}

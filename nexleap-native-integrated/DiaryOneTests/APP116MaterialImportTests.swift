import AVFoundation
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import DiaryOneInternal

struct APP116MaterialImportTests {
    @Test func filesImportCopiesOnlySelectionAndPreservesOriginalBytes() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try writeImage(to: root.appendingPathComponent("selected.jpg"))
        let unselected = root.appendingPathComponent("unselected.jpg")
        try Data("unselected".utf8).write(to: unselected)
        let original = try Data(contentsOf: source)
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("store"))
        let before = Date()
        let receipt = try await PhotoLibraryImportService().importFiles([source], into: store)
        let asset = try #require(receipt.importedAssets.first)
        #expect(receipt.importedAssets.count == 1)
        #expect(asset.source == .localFileTest)
        #expect(asset.kind == .photo)
        #expect(asset.captureTimeTrust == .importFallback)
        #expect(asset.captureTimeZoneSource == .importDeviceFallback)
        #expect(asset.sourceAssetIdentifier == nil)
        #expect(asset.location == nil)
        #expect(asset.capturedAt >= before && asset.capturedAt <= Date())
        #expect(asset.pixelWidth == 32 && asset.pixelHeight == 48)
        #expect(try Data(contentsOf: source) == original)
        #expect(try Data(contentsOf: unselected) == Data("unselected".utf8))
        #expect(try Data(contentsOf: await store.mediaURL(for: asset)) == original)
        #expect(try await store.snapshot().assets.count == 1)
    }

    @Test func exactDuplicatesAreSkippedWithinAndAcrossSelections() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try writeImage(to: root.appendingPathComponent("selected.jpg"))
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("store"))
        let first = try await PhotoLibraryImportService().importFiles([source, source], into: store)
        #expect(first.importedAssets.count == 1 && first.duplicateCount == 1)
        let second = try await PhotoLibraryImportService().importFiles([source], into: store)
        #expect(second.importedAssets.isEmpty && second.duplicateCount == 1)
        #expect(try await store.snapshot().assets.count == 1)
    }

    @Test func embeddedEXIFCaptureOffsetAndSouthernWesternCoordinatesAreRetained() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try writeImage(to: root.appendingPathComponent("metadata.jpg"), properties: [
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2026:10:22 23:30:00",
                kCGImagePropertyExifOffsetTimeOriginal: "-03:30"
            ],
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 33.25,
                kCGImagePropertyGPSLatitudeRef: "S",
                kCGImagePropertyGPSLongitude: 70.5,
                kCGImagePropertyGPSLongitudeRef: "W",
                kCGImagePropertyGPSAltitude: 12.5,
                kCGImagePropertyGPSAltitudeRef: 1
            ]
        ])
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("store"))
        let receipt = try await PhotoLibraryImportService().importFiles([source], into: store)
        let asset = try #require(receipt.importedAssets.first)
        #expect(asset.capturedAt == ISO8601DateFormatter().date(from: "2026-10-23T03:00:00Z"))
        #expect(asset.localDay.rawValue == "2026-10-22")
        #expect(asset.captureTimeTrust == .embeddedMetadata)
        #expect(asset.captureTimeZoneSource == .embeddedOffset)
        #expect(asset.captureUTCOffsetMinutes == -210)
        let location = try #require(asset.location)
        #expect(abs(location.latitude - (-33.25)) < 0.00001)
        #expect(abs(location.longitude - (-70.5)) < 0.00001)
        #expect(location.altitudeMeters == -12.5)
        #expect(location.source == .embeddedMetadata)
    }

    @Test func captureDateDoesNotBorrowTheDigitizedDateOffset() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try writeImage(to: root.appendingPathComponent("unpaired.jpg"), properties: [
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2026:10:22 09:30:00",
                kCGImagePropertyExifDateTimeDigitized: "2026:10:23 09:30:00",
                kCGImagePropertyExifOffsetTimeDigitized: "+08:00"
            ]
        ])
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("store"))
        let receipt = try await PhotoLibraryImportService().importFiles([source], into: store)
        let asset = try #require(receipt.importedAssets.first)
        #expect(asset.captureTimeTrust == .embeddedMetadata)
        #expect(asset.captureTimeZoneSource == .importDeviceFallback)
        #expect(asset.location == nil)
    }

    @Test func digitizationAndModificationOnlyJPEGsDoNotBecomeCaptureChronology() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("store"))
        let fixtures: [(String, [CFString: Any])] = [
            ("digitized", [kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeDigitized: "2026:09:01 12:30:00",
                kCGImagePropertyExifOffsetTimeDigitized: "+08:00"
            ]]),
            ("modified", [
                // ImageIO omits the TIFF dictionary on readback when DateTime is its only tag.
                kCGImagePropertyTIFFDictionary: [
                    kCGImagePropertyTIFFOrientation: 1,
                    kCGImagePropertyTIFFDateTime: "2026:09:02 14:30:00"
                ],
                kCGImagePropertyExifDictionary: [kCGImagePropertyExifOffsetTime: "+05:45"]
            ])
        ]
        for (name, requestedProperties) in fixtures {
            let source = try writeImage(to: root.appendingPathComponent("\(name).jpg"), properties: requestedProperties)
            let originalBytes = try Data(contentsOf: source)
            let imageSource = try #require(CGImageSourceCreateWithURL(source as CFURL, nil))
            let properties = try #require(CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any])
            let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
            #expect(exif?[kCGImagePropertyExifDateTimeOriginal] == nil)
            if name == "digitized" {
                #expect(exif?[kCGImagePropertyExifDateTimeDigitized] as? String == "2026:09:01 12:30:00")
                #expect(exif?[kCGImagePropertyExifOffsetTimeDigitized] as? String == "+08:00")
            } else {
                let tiff = try #require(properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any])
                #expect(tiff[kCGImagePropertyTIFFDateTime] as? String == "2026:09:02 14:30:00")
                #expect(exif?[kCGImagePropertyExifOffsetTime] as? String == "+05:45")
            }
            let receipt = try await PhotoLibraryImportService().importFiles([source], into: store)
            let asset = try #require(receipt.importedAssets.first)
            #expect(asset.capturedAt == asset.importedAt)
            #expect(asset.captureTimeTrust == .importFallback)
            #expect(asset.captureTimeZoneSource == .importDeviceFallback)
            let preview = ImportMetadataPreview(asset: asset)
            #expect(preview.capture.instantUTC == nil)
            #expect(preview.capture.localDateTime == nil)
            #expect(preview.capture.utcOffsetMinutes == nil)
            #expect(!preview.hasCapturedTime)
            #expect(try Data(contentsOf: source) == originalBytes)
            #expect(try Data(contentsOf: await store.mediaURL(for: asset)) == originalBytes)
        }
    }

    @Test func originalCaptureEvidenceIgnoresDigitizationAndModificationMetadata() throws {
        let importer = PhotoLibraryImportService()
        var exif: [CFString: Any] = [
            kCGImagePropertyExifDateTimeDigitized: "2026:09:03 12:00:00",
            kCGImagePropertyExifOffsetTimeDigitized: "+08:00",
            kCGImagePropertyExifOffsetTime: "+05:45"
        ]
        var properties: [CFString: Any] = [
            kCGImagePropertyExifDictionary: exif,
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFDateTime: "2026:09:04 12:00:00"]
        ]
        #expect(importer.imageCaptureTime(properties) == nil)
        exif[kCGImagePropertyExifDateTimeOriginal] = "2026:02:31 09:00:00"
        properties[kCGImagePropertyExifDictionary] = exif
        #expect(importer.imageCaptureTime(properties) == nil)
        exif[kCGImagePropertyExifDateTimeOriginal] = "2026:09:01 09:00:00"
        properties[kCGImagePropertyExifDictionary] = exif
        let unzoned = try #require(importer.imageCaptureTime(properties))
        #expect(unzoned.timeZone == nil)
        exif[kCGImagePropertyExifOffsetTimeOriginal] = "-03:30"
        properties[kCGImagePropertyExifDictionary] = exif
        let capture = try #require(importer.imageCaptureTime(properties))
        #expect(capture.date == ISO8601DateFormatter().date(from: "2026-09-01T12:30:00Z"))
        #expect(capture.timeZone?.secondsFromGMT(for: capture.date) == -12_600)
    }

    @Test func invalidDateAndCoordinatesAreNotInventedAsCaptureEvidence() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("store"))
        let source = try writeImage(to: root.appendingPathComponent("invalid.jpg"), properties: [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:02:31 09:30:00"],
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 91.0,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 121.0,
                kCGImagePropertyGPSLongitudeRef: "E"
            ]
        ])
        // Assert the actual encoded fixture, not just the writer's requested
        // dictionary. ImageIO changes invalid "X" to "N" and clamps 181° to 180°.
        let imageSource = try #require(CGImageSourceCreateWithURL(source as CFURL, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any])
        let gps = try #require(properties[kCGImagePropertyGPSDictionary] as? [CFString: Any])
        #expect((gps[kCGImagePropertyGPSLatitude] as? NSNumber)?.doubleValue == 91)
        let exif = try #require(properties[kCGImagePropertyExifDictionary] as? [CFString: Any])
        #expect(exif[kCGImagePropertyExifDateTimeOriginal] as? String == "2026:02:31 09:30:00")
        let receipt = try await PhotoLibraryImportService().importFiles([source], into: store)
        let asset = try #require(receipt.importedAssets.first)
        #expect(asset.captureTimeTrust == .importFallback)
        #expect(asset.location == nil)
    }

    @Test func invalidCoordinateDictionaryIsRejectedBeforeAnyWriterNormalization() {
        let importer = PhotoLibraryImportService()
        let valid: [CFString: Any] = [
            kCGImagePropertyGPSLatitude: 32.0, kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 121.0, kCGImagePropertyGPSLongitudeRef: "E"
        ]
        #expect(importer.imageLocation([kCGImagePropertyGPSDictionary: valid]) != nil)
        let invalidValues: [(CFString, Any?)] = [
            (kCGImagePropertyGPSLatitudeRef, "X"), (kCGImagePropertyGPSLongitudeRef, "Q"),
            (kCGImagePropertyGPSLatitudeRef, nil), (kCGImagePropertyGPSLongitudeRef, nil),
            (kCGImagePropertyGPSLatitude, 91.0), (kCGImagePropertyGPSLongitude, 181.0),
            (kCGImagePropertyGPSLatitude, -32.0), (kCGImagePropertyGPSLongitude, Double.nan)
        ]
        for (key, value) in invalidValues {
            var invalid = valid
            invalid[key] = value
            #expect(importer.imageLocation([kCGImagePropertyGPSDictionary: invalid]) == nil)
        }
    }

    @Test func libraryInstantOnlyBorrowsAnOffsetFromTheSameCaptureInstant() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let zone = try #require(TimeZone(secondsFromGMT: 20_700))
        #expect(PhotoLibraryImportService.pairedEmbeddedTimeZone(libraryDate: nil, embeddedDate: date, embeddedTimeZone: zone) == zone)
        #expect(PhotoLibraryImportService.pairedEmbeddedTimeZone(libraryDate: date.addingTimeInterval(1), embeddedDate: date, embeddedTimeZone: zone) == zone)
        #expect(PhotoLibraryImportService.pairedEmbeddedTimeZone(libraryDate: date.addingTimeInterval(-1), embeddedDate: date, embeddedTimeZone: zone) == zone)
        #expect(PhotoLibraryImportService.pairedEmbeddedTimeZone(libraryDate: date.addingTimeInterval(1.01), embeddedDate: date, embeddedTimeZone: zone) == nil)
        #expect(PhotoLibraryImportService.pairedEmbeddedTimeZone(libraryDate: date.addingTimeInterval(86_400), embeddedDate: date, embeddedTimeZone: zone) == nil)
        #expect(PhotoLibraryImportService.pairedEmbeddedTimeZone(libraryDate: date, embeddedDate: nil, embeddedTimeZone: zone) == nil)
        #expect(PhotoLibraryImportService.pairedEmbeddedTimeZone(libraryDate: date, embeddedDate: date, embeddedTimeZone: nil) == nil)
    }

    @Test func quickTimeStringCaptureDecodesOnlyExplicitOffsetAndPreservesAbsoluteDatePriority() throws {
        let importer = PhotoLibraryImportService()
        let expected = try #require(ISO8601DateFormatter().date(from: "2026-10-22T18:30:30Z"))
        let value = try #require(importer.decodedVideoCapture(dateValue: nil, stringValue: "2026-10-23T00:15:30+05:45"))
        #expect(value.date == expected)
        #expect(value.timeZone?.secondsFromGMT(for: expected) == 20_700)
        let fractional = try #require(importer.decodedVideoCapture(dateValue: nil, stringValue: "2026-10-22T18:30:30.250Z"))
        #expect(abs(fractional.date.timeIntervalSince(expected) - 0.25) < 0.001)
        #expect(fractional.timeZone?.secondsFromGMT() == 0)
        #expect(importer.decodedVideoCapture(dateValue: nil, stringValue: "2026-10-23T00:15:30") == nil)
        #expect(importer.decodedVideoCapture(dateValue: nil, stringValue: "not-a-date+08:00") == nil)
        let unzonedAbsolute = try #require(importer.decodedVideoCapture(dateValue: expected, stringValue: nil))
        #expect(unzonedAbsolute.date == expected && unzonedAbsolute.timeZone == nil)
        let conflict = try #require(importer.decodedVideoCapture(dateValue: expected.addingTimeInterval(3_600), stringValue: "2026-10-23T00:15:30+05:45"))
        #expect(conflict.date == expected.addingTimeInterval(3_600))
        #expect(conflict.timeZone == nil)
    }

    @Test func syntheticMOVMetadataSurvivesActualFileImport() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("synthetic-capture.mov")
        try await writeMetadataMovie(to: source)
        let before = try Data(contentsOf: source)
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("store"))
        let receipt = try await PhotoLibraryImportService().importFiles([source], into: store)
        let asset = try #require(receipt.importedAssets.first)
        #expect(asset.kind == .video)
        #expect(asset.source == .localFileTest)
        #expect(asset.captureTimeTrust == .embeddedMetadata)
        #expect(asset.captureTimeZoneSource == .embeddedOffset)
        #expect(asset.captureUTCOffsetMinutes == 345)
        #expect(asset.capturedAt == ISO8601DateFormatter().date(from: "2026-10-22T18:30:30Z"))
        #expect(asset.localDay.rawValue == "2026-10-23")
        #expect(asset.pixelWidth == 144 && asset.pixelHeight == 256)
        let duration = try #require(asset.durationSeconds)
        #expect(abs(duration - 1) < 0.1)
        let location = try #require(asset.location)
        #expect(abs(location.latitude - 31.2304) < 0.00001)
        #expect(abs(location.longitude - 121.4737) < 0.00001)
        #expect(location.altitudeMeters == 6.5)
        #expect(try Data(contentsOf: source) == before)
        #expect(try Data(contentsOf: await store.mediaURL(for: asset)) == before)
        #expect(try await store.snapshot().assets.first?.capturedAt == asset.capturedAt)
    }

    @Test func aFailedItemRollsBackTheEntireSelection() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try writeImage(to: root.appendingPathComponent("selected.jpg"))
        let corrupt = root.appendingPathComponent("broken.mp4")
        try Data("not video".utf8).write(to: corrupt)
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("store"))
        await #expect(throws: PhotoLibraryImportError.self) {
            _ = try await PhotoLibraryImportService().importFiles([source, corrupt], into: store)
        }
        #expect(try await store.snapshot().assets.isEmpty)
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(FileManager.default.fileExists(atPath: corrupt.path))
    }

    @Test func filesDoNotResolveDirectoriesSymlinksOrRemoteURLs() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try writeImage(to: root.appendingPathComponent("selected.jpg"))
        let link = root.appendingPathComponent("alias.jpg")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("store"))
        for url in [root, link, URL(string: "https://example.invalid/unselected.jpg")!] {
            await #expect(throws: (any Error).self) {
                _ = try await PhotoLibraryImportService().importFiles([url], into: store)
            }
        }
        #expect(try await store.snapshot().assets.isEmpty)
    }

    @Test func emptyOversizedAndCancelledSelectionsDoNotCommit() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try writeImage(to: root.appendingPathComponent("selected.jpg"))
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("store"))
        for urls in [[], Array(repeating: source, count: 151)] {
            await #expect(throws: PhotoLibraryImportError.self) {
                _ = try await PhotoLibraryImportService().importFiles(urls, into: store)
            }
        }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await PhotoLibraryImportService().importFiles([source], into: store)
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(try await store.snapshot().assets.isEmpty)
    }

    @Test func sourceDecodingPreservesLegacyAndTruthfulFilesIdentity() throws {
        for source in [RawAssetSource.photoLibraryTest, .diaryOneAuto, .diaryOneManual, .localFileTest] {
            #expect(try JSONDecoder().decode(RawAssetSource.self, from: JSONEncoder().encode(source)) == source)
        }
        #expect(try JSONDecoder().decode(RawAssetSource.self, from: Data("\"PHOTO_LIBRARY_TEST\"".utf8)) == .photoLibraryTest)
        // A pre-APP116 binary's strict enum cannot accept this new value. This is
        // a deliberate forward-data downgrade boundary, not a reversible migration.
        enum LegacySource: String, Decodable { case photos = "PHOTO_LIBRARY_TEST" }
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(LegacySource.self, from: Data("\"LOCAL_FILE_TEST\"".utf8))
        }
    }

    @Test func cancellationFromFinalProgressCallbackCannotCommit() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let storeRoot = root.appendingPathComponent("store")
        let store = FileRawAssetStore(rootURL: storeRoot)
        let selected = try writeImage(to: root.appendingPathComponent("selected.jpg"))
        let task = Task {
            try await PhotoLibraryImportService().importFiles([selected], into: store) { progress in
                if progress.completed == progress.total {
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            }
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(try await store.snapshot().assets.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: storeRoot.appendingPathComponent("raw-asset-ledger.json").path))
        #expect(!FileManager.default.fileExists(atPath: storeRoot.appendingPathComponent("compatibility-receipts").path))
        #expect(FileManager.default.fileExists(atPath: selected.path))
    }

    @Test func cancelledCallerCannotEnterTheStoreCommitTransaction() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("store"))
        let draft = try await store.beginImport()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await store.commitImport([], from: draft)
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(try await store.snapshot().assets.isEmpty)
        await store.cancelImport(draft)
    }

    @Test func localFilesCannotEnterExistingCloudResearchSourceStaging() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try writeImage(to: root.appendingPathComponent("selected.jpg"))
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("store"))
        let receipt = try await PhotoLibraryImportService().importFiles([source], into: store)
        let id = try #require(receipt.importedAssets.first?.id)
        let target = root.appendingPathComponent("research.jpg")
        await #expect(throws: ResearchAdmissionError.self) {
            _ = try await store.stageResearchOriginal(id: id, destination: target, byteLimit: 1_000_000)
        }
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }

    @Test func compatibilityReceiptPreservesExactPriorLedgerWithoutHiddenMediaCopies() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let storeRoot = root.appendingPathComponent("store")
        let store = FileRawAssetStore(rootURL: storeRoot)
        let draft = try await store.beginImport()
        let priorURL = try writeImage(to: draft.directory.appendingPathComponent("legacy.jpg"))
        let priorBytes = try Data(contentsOf: priorURL)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let legacy = PreparedRawAsset(id: UUID(), source: .photoLibraryTest, kind: .photo,
                                      importedAt: date, capturedAt: date, captureTimeTrust: .photoLibraryAsset,
                                      captureTimeZoneIdentifier: "UTC", captureUTCOffsetMinutes: 0,
                                      localDay: LocalDay(date: date, timeZone: TimeZone(secondsFromGMT: 0)!),
                                      durationSeconds: nil, pixelWidth: 32, pixelHeight: 48,
                                      fileSizeBytes: Int64(priorBytes.count),
                                      contentSHA256: SHA256.hash(data: priorBytes).map { String(format: "%02x", $0) }.joined(),
                                      selectionOrder: 0, stagedFilename: "legacy.jpg")
        let legacyReceipt = try await store.commitImport([legacy], from: draft)
        let oldLedger = try Data(contentsOf: storeRoot.appendingPathComponent("raw-asset-ledger.json"))
        let selected = try writeImage(to: root.appendingPathComponent("new.jpg"), red: 0.7)
        _ = try await PhotoLibraryImportService().importFiles([selected], into: store)
        let receipts = try FileManager.default.contentsOfDirectory(at: storeRoot.appendingPathComponent("compatibility-receipts"), includingPropertiesForKeys: nil)
        #expect(receipts.count == 1)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let receipt = try decoder.decode(RawAssetCompatibilityReceipt.self, from: Data(contentsOf: #require(receipts.first)))
        #expect(receipt.priorLedgerData == oldLedger)
        #expect(receipt.priorLedgerExisted)
        #expect(receipt.priorLedgerSHA256 == SHA256.hash(data: oldLedger).map { String(format: "%02x", $0) }.joined())
        #expect(!receipt.containsMediaBackup && !receipt.legacyBinaryCanReadNewSource)
        #expect(receipt.introducedSource == "LOCAL_FILE_TEST")
        #expect(try await store.snapshot().assets.first(where: { $0.id == legacy.id }) == legacyReceipt.importedAssets.first)
        #expect(try Data(contentsOf: await store.mediaURL(for: #require(legacyReceipt.importedAssets.first))) == priorBytes)
        #expect(receipts.allSatisfy { $0.pathExtension == "json" })
    }

    @Test func failedCompatibilityReceiptPreventsLocalFileCommit() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let storeRoot = root.appendingPathComponent("store")
        let store = FileRawAssetStore(rootURL: storeRoot)
        _ = try await store.snapshot()
        // A file where the receipt directory belongs simulates an unwritable
        // compatibility checkpoint without changing machine permissions.
        try Data("blocked".utf8).write(to: storeRoot.appendingPathComponent("compatibility-receipts"))
        let source = try writeImage(to: root.appendingPathComponent("selected.jpg"))
        await #expect(throws: (any Error).self) {
            _ = try await PhotoLibraryImportService().importFiles([source], into: store)
        }
        #expect(try await store.snapshot().assets.isEmpty)
        #expect(FileManager.default.fileExists(atPath: source.path))
    }

    @MainActor
    @Test func importingWithRestoredCloudModeDoesNotGenerateOrDispatch() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "APP116-\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let store = FileRawAssetStore(rootURL: root.appendingPathComponent("store"))
        let archive = FileDiaryArchive(rootURL: root.appendingPathComponent("archive"))
        let model = DiaryOneAppModel(rawAssetStore: store, diaryArchive: archive,
                                    evidenceBuilder: AppLibraryEvidenceBuilder(archiveRoot: root.appendingPathComponent("evidence"), rawAssetStore: store),
                                    preferences: preferences)
        model.pipelineMode = .cloudJobR2
        await model.importFiles([try writeImage(to: root.appendingPathComponent("selected.jpg"))])
        #expect(model.rawAssets.count == 1)
        #expect(model.results.isEmpty && model.runs.isEmpty)
        #expect(model.importProgress == nil)
        #expect(model.alert == nil)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("evidence").path))
        guard case .imported(let receipt) = model.lastImportOutcome else {
            Issue.record("An actual commit receipt is required")
            return
        }
        #expect(receipt.importedAssets.count == 1)
    }

    private func temporaryDirectory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("APP116-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    /// Small synthetic local fixture, not a camera/device-quality acceptance test.
    private func writeMetadataMovie(to url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let creation = AVMutableMetadataItem()
        creation.identifier = .quickTimeMetadataCreationDate
        creation.dataType = kCMMetadataBaseDataType_UTF8 as String
        creation.value = "2026-10-23T00:15:30+05:45" as NSString
        let location = AVMutableMetadataItem()
        location.identifier = .quickTimeMetadataLocationISO6709
        location.dataType = kCMMetadataBaseDataType_UTF8 as String
        location.value = "+31.2304+121.4737+0006.5/" as NSString
        writer.metadata = [creation, location]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 144, AVVideoHeightKey: 256
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: 144, kCVPixelBufferHeightKey as String: 256
        ])
        guard writer.canAdd(input) else { throw CocoaError(.featureUnsupported) }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<10 {
            let deadline = Date().addingTimeInterval(10)
            while !input.isReadyForMoreMediaData {
                try Task.checkCancellation()
                guard writer.status == .writing, Date() < deadline else {
                    writer.cancelWriting()
                    throw writer.error ?? CocoaError(.fileWriteUnknown)
                }
                await Task.yield()
            }
            let pool = try #require(adaptor.pixelBufferPool)
            var buffer: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                  let buffer else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer) {
                memset(base, Int32(frame * 20), CVPixelBufferGetDataSize(buffer))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 10)) else {
                throw writer.error ?? CocoaError(.fileWriteUnknown)
            }
        }
        writer.endSession(atSourceTime: CMTime(value: 1, timescale: 1))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }

    @discardableResult
    private func writeImage(to url: URL, red: CGFloat = 0.2, properties: [CFString: Any]? = nil) throws -> URL {
        let context = try #require(CGContext(data: nil, width: 32, height: 48, bitsPerComponent: 8,
                                            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: red, green: 0.4, blue: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 32, height: 48))
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, properties as CFDictionary?)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }
}

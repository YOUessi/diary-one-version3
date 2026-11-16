import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import DiaryOneInternal

/// APP107: all originals, ledgers, packages and mutations belong to the test's
/// isolated temporary root. No Photos API, production library, network or phone.
struct ResearchEvidenceReceiptTests {
    @Test(arguments: [ResearchAlgorithmRevision.r1, .r2])
    func reopenRetainsExactPackageOrderProvenanceBudgetAndRevision(_ revision: ResearchAlgorithmRevision) async throws {
        let fixture = try await makeFixture(revision: revision)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let store = FileResearchEvidenceReceiptStore(baseURL: fixture.root)
        let saved = try await store.save(package: fixture.package)
        #expect(saved.schemaVersion == 1)
        #expect(saved.revision == revision)
        #expect(saved.manifestSHA256 == fixture.package.request.manifestSHA256)
        #expect(saved.manifestByteCount == fixture.package.request.manifestData.count)
        #expect(saved.sessionID == fixture.package.request.sessionID)
        #expect(saved.packageID.uuidString == fixture.package.directory.lastPathComponent)
        #expect(saved.selectedRawAssetIDs == fixture.sources.map(\.id))
        #expect(saved.sourceSnapshots == fixture.sources)
        #expect(saved.budget.maxAssets == fixture.budget.maxAssets)
        #expect(saved.budget.maxOriginalBytes == fixture.budget.maxOriginalBytes)
        #expect(saved.budget.maxFrames == fixture.budget.maxFrames)
        #expect(saved.budget.maxPayloadBytes == fixture.budget.maxPayloadBytes)

        let otherRevision: ResearchAlgorithmRevision = revision == .r1 ? .r2 : .r1
        let other = try await ResearchEvidencePackageBuilder(baseURL: fixture.root, store: fixture.library,
            budget: fixture.budget, revision: otherRevision).build(selectedIDs: fixture.sources.map(\.id))
        let otherReceipt = try await store.save(package: other)
        #expect(otherReceipt.revision != saved.revision)
        #expect(other.directory.deletingLastPathComponent() != fixture.package.directory.deletingLastPathComponent())
        #expect(otherReceipt.manifestSHA256 != saved.manifestSHA256)

        let receiptURL = receiptURL(root: fixture.root, hash: saved.manifestSHA256)
        #expect(!receiptURL.path.hasPrefix(fixture.package.directory.path + "/"))
        let exactPaths = Set(fixture.payload.parts.map(\.relativePath))
        try ResearchEvidenceIO.exactInventory(root: fixture.package.directory, files: exactPaths)
        // Full source snapshots remain local to the receipt, not an upload part.
        #expect(fixture.payload.parts.first?.relativePath == "bundle.json")
        #expect(fixture.payload.parts.count == 3)
        #expect(fixture.payload.parts.allSatisfy { !$0.relativePath.contains("receipt") })

        // Remove only these generated originals while keeping the imported ledger.
        // A successful reopen/checkedPayload now cannot have re-decoded originals.
        let ledgerBefore = try Data(contentsOf: ledgerURL(fixture.root))
        for source in fixture.sources {
            let original = try await fixture.library.mediaURL(for: source)
            try FileManager.default.removeItem(at: original)
        }
        let reopenedStore = FileResearchEvidenceReceiptStore(baseURL: fixture.root)
        let loaded = try await reopenedStore.load(manifestSHA256: saved.manifestSHA256)
        #expect(loaded == saved)
        let reopened = try await reopenedStore.reopen(manifestSHA256: saved.manifestSHA256)
        #expect(reopened.directory == fixture.package.directory)
        #expect(reopened.selectedRawAssetIDs == fixture.sources.map(\.id))
        #expect(reopened.request.revision == revision)
        #expect(reopened.request.sessionID == fixture.package.request.sessionID)
        #expect(reopened.request.manifestData == fixture.package.request.manifestData)
        #expect(reopened.request.manifestSHA256 == fixture.package.request.manifestSHA256)
        let payload = try await reopened.checkedPayload(selectedIDs: reopened.selectedRawAssetIDs, store: fixture.library)
        #expect(payload.parts.map(\.relativePath) == fixture.payload.parts.map(\.relativePath))
        #expect(payload.parts.map(\.data) == fixture.payload.parts.map(\.data))
        #expect(payload.parts.map { PinnedResearchSchema.digest($0.data) } == fixture.payload.parts.map { PinnedResearchSchema.digest($0.data) })
        let ledgerAfter = try Data(contentsOf: ledgerURL(fixture.root))
        #expect(ledgerAfter == ledgerBefore)
        let otherReopened = try await reopenedStore.reopen(manifestSHA256: otherReceipt.manifestSHA256)
        #expect(otherReopened.request.revision == otherRevision)
        #expect(otherReopened.request.manifestData == other.request.manifestData)
        // No fallback to the other revision and no creation of a replacement package.
        for version in [revision, otherRevision] {
            let entries = try FileManager.default.contentsOfDirectory(atPath: fixture.root.appendingPathComponent(version.evidenceDirectoryName).path)
            #expect(entries.count == 1)
        }
    }

    @Test(arguments: ["missingReceipt", "malformedReceipt", "missingManifest", "changedManifest", "missingFrame", "changedFrame",
                      "wrongRevision", "wrongPackageUUID", "wrongSessionID", "selectionOrder", "sourceHash", "unknownSchema", "receiptLink",
                      "receiptHardLink", "packageLink", "versionRootLink", "manifestHardLink", "frameLink", "frameHardLink", "extraEntry", "budgetExceeded"])
    func corruptMissingOrLinkedEvidenceCannotReopen(_ mutation: String) async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let store = FileResearchEvidenceReceiptStore(baseURL: fixture.root)
        let receipt = try await store.save(package: fixture.package)
        let receiptFile = receiptURL(root: fixture.root, hash: receipt.manifestSHA256)
        let framePart = try #require(fixture.payload.parts.dropFirst().first)
        let frame = fixture.package.directory.appendingPathComponent(framePart.relativePath)
        let manifest = fixture.package.directory.appendingPathComponent("bundle.json")
        switch mutation {
        case "missingReceipt": try FileManager.default.removeItem(at: receiptFile)
        case "malformedReceipt": try Data("not-json".utf8).write(to: receiptFile)
        case "missingManifest": try FileManager.default.removeItem(at: manifest)
        case "changedManifest": try (fixture.package.request.manifestData + Data([32])).write(to: manifest)
        case "missingFrame": try FileManager.default.removeItem(at: frame)
        case "changedFrame": try Data("changed-frame".utf8).write(to: frame)
        case "wrongRevision": try changeReceipt(receiptFile, path: ["revision"], value: "r1")
        case "wrongPackageUUID": try changeReceipt(receiptFile, path: ["packageID"], value: UUID().uuidString)
        case "wrongSessionID": try changeReceipt(receiptFile, path: ["sessionID"], value: UUID().uuidString.lowercased())
        case "selectionOrder":
            let object = try receiptObject(receiptFile)
            let sources = try #require(object["sourceSnapshots"] as? [Any])
            try changeReceipt(receiptFile, path: ["sourceSnapshots"], value: Array(sources.reversed()))
        case "sourceHash": try changeReceipt(receiptFile, path: ["sourceSnapshots", "0", "contentSHA256"], value: String(repeating: "0", count: 64))
        case "unknownSchema": try changeReceipt(receiptFile, path: ["schemaVersion"], value: 99)
        case "receiptLink", "receiptHardLink":
            try replaceWithLink(receiptFile, target: fixture.root.appendingPathComponent("relocated-receipt.json"), hard: mutation == "receiptHardLink")
        case "packageLink":
            try replaceWithLink(fixture.package.directory, target: fixture.root.appendingPathComponent("relocated-package"), hard: false)
        case "versionRootLink":
            try replaceWithLink(fixture.package.directory.deletingLastPathComponent(), target: fixture.root.appendingPathComponent("relocated-version"), hard: false)
        case "manifestHardLink":
            try replaceWithLink(manifest, target: fixture.root.appendingPathComponent("relocated-bundle.json"), hard: true)
        case "frameLink", "frameHardLink":
            try replaceWithLink(frame, target: fixture.root.appendingPathComponent("relocated-frame.jpg"), hard: mutation == "frameHardLink")
        case "extraEntry": try Data("not-selected".utf8).write(to: fixture.package.directory.appendingPathComponent("extra.bin"))
        default: try changeReceipt(receiptFile, path: ["budget", "maxFrames"], value: 1)
        }
        let restarted = FileResearchEvidenceReceiptStore(baseURL: fixture.root)
        if mutation == "missingReceipt" {
            let loaded = try await restarted.load(manifestSHA256: receipt.manifestSHA256)
            #expect(loaded == nil)
        }
        await #expect(throws: (any Error).self) { try await restarted.reopen(manifestSHA256: receipt.manifestSHA256) }
        // Never rebuild from still-existing originals to satisfy an old receipt.
        if !["packageLink", "versionRootLink"].contains(mutation) {
            let entries = try FileManager.default.contentsOfDirectory(atPath: fixture.package.directory.deletingLastPathComponent().path)
            #expect(entries == [fixture.package.directory.lastPathComponent])
        }
    }

    @Test(arguments: ["deleted", "changed"])
    func reconstructedPackageStillRequiresOriginalLedgerMembership(_ mutation: String) async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let receipt = try await FileResearchEvidenceReceiptStore(baseURL: fixture.root).save(package: fixture.package)
        if mutation == "deleted" {
            _ = try await fixture.library.deleteAssets(for: fixture.sources[0].localDay)
        } else {
            // This is the test's own local ledger, not a Photos-library read/write.
            try changeReceipt(ledgerURL(fixture.root), path: ["assets", "0", "relativeMediaPath"], value: "different-test-file.jpg")
        }
        let reopened = try await FileResearchEvidenceReceiptStore(baseURL: fixture.root).reopen(manifestSHA256: receipt.manifestSHA256)
        #expect(reopened.request.manifestData == fixture.package.request.manifestData)
        let freshLibrary = FileRawAssetStore(rootURL: fixture.root.appendingPathComponent("library"))
        await #expect(throws: (any Error).self) {
            try await reopened.checkedPayload(selectedIDs: reopened.selectedRawAssetIDs, store: freshLibrary)
        }
        let originalBytes = try Data(contentsOf: fixture.package.directory.appendingPathComponent("bundle.json"))
        #expect(originalBytes == fixture.package.request.manifestData)
    }

    @Test func receiptCannotExceedApplicationPayloadCeiling() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let receipt = try await FileResearchEvidenceReceiptStore(baseURL: fixture.root).save(package: fixture.package)
        let value = 256 * 1_024 * 1_024 + 1
        try changeReceipt(receiptURL(root: fixture.root, hash: receipt.manifestSHA256), path: ["budget", "maxPayloadBytes"], value: value)
        let restarted = FileResearchEvidenceReceiptStore(baseURL: fixture.root)
        await #expect(throws: (any Error).self) { try await restarted.reopen(manifestSHA256: receipt.manifestSHA256) }
    }

    @Test func saveIsImmutableIdempotentAndDoesNotOverwriteAConflictingReceipt() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let receipt = try await FileResearchEvidenceReceiptStore(baseURL: fixture.root).save(package: fixture.package)
        let url = receiptURL(root: fixture.root, hash: receipt.manifestSHA256)
        let before = try Data(contentsOf: url)
        let noRewrite = FileResearchEvidenceReceiptStore(baseURL: fixture.root, writer: { _, _ in throw ReceiptInjectedFailure.write })
        let repeated = try await noRewrite.save(package: fixture.package)
        #expect(repeated == receipt)
        let afterRepeated = try Data(contentsOf: url)
        #expect(afterRepeated == before)

        // A positive but different budget is a distinct immutable receipt. It
        // cannot be silently replaced by saving the original in-memory package.
        try changeReceipt(url, path: ["budget", "maxAssets"], value: 3)
        let conflicting = try Data(contentsOf: url)
        await #expect(throws: (any Error).self) {
            try await FileResearchEvidenceReceiptStore(baseURL: fixture.root).save(package: fixture.package)
        }
        let preserved = try Data(contentsOf: url)
        #expect(preserved == conflicting)
        let payload = try await fixture.package.checkedPayload(selectedIDs: fixture.sources.map(\.id), store: fixture.library)
        #expect(payload.parts.map(\.data) == fixture.payload.parts.map(\.data))
    }

    @Test(arguments: [false, true])
    func writeFailureNeverDeletesPackageOrClaimsACompleteSave(_ writeBeforeThrow: Bool) async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let failing = FileResearchEvidenceReceiptStore(baseURL: fixture.root, writer: { data, url in
            if writeBeforeThrow { try data.write(to: url, options: .atomic) }
            throw ReceiptInjectedFailure.write
        })
        await #expect(throws: (any Error).self) { try await failing.save(package: fixture.package) }
        let url = receiptURL(root: fixture.root, hash: fixture.package.request.manifestSHA256)
        if writeBeforeThrow {
            #expect(FileManager.default.fileExists(atPath: url.path))
            let preserved = try Data(contentsOf: url)
            let restored = try await FileResearchEvidenceReceiptStore(baseURL: fixture.root).load(manifestSHA256: fixture.package.request.manifestSHA256)
            #expect(restored?.manifestSHA256 == fixture.package.request.manifestSHA256)
            let afterRead = try Data(contentsOf: url)
            #expect(afterRead == preserved)
        } else {
            let absent = try await FileResearchEvidenceReceiptStore(baseURL: fixture.root).load(manifestSHA256: fixture.package.request.manifestSHA256)
            #expect(absent == nil)
        }
        let payload = try await fixture.package.checkedPayload(selectedIDs: fixture.sources.map(\.id), store: fixture.library)
        #expect(payload.parts.map(\.data) == fixture.payload.parts.map(\.data))
    }

    @Test func anotherBaseDirectoryCannotRegisterThisPackage() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let otherBase = fixture.root.appendingPathComponent("other-scope")
        try FileManager.default.createDirectory(at: otherBase, withIntermediateDirectories: false)
        let otherStore = FileResearchEvidenceReceiptStore(baseURL: otherBase)
        await #expect(throws: (any Error).self) { try await otherStore.save(package: fixture.package) }
        let receipt = try await otherStore.load(manifestSHA256: fixture.package.request.manifestSHA256)
        #expect(receipt == nil)
        let original = try Data(contentsOf: fixture.package.directory.appendingPathComponent("bundle.json"))
        #expect(original == fixture.package.request.manifestData)
    }

    private struct Fixture {
        let root: URL
        let library: FileRawAssetStore
        let sources: [RawAsset]
        let budget: ResearchEvidenceBudget
        let package: ResearchEvidencePackage
        let payload: ResearchEvidencePayload
    }

    private enum ReceiptInjectedFailure: Error, Equatable { case write }

    private func makeFixture(revision: ResearchAlgorithmRevision = .r2) async throws -> Fixture {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("EvidenceReceiptTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        do {
            let library = FileRawAssetStore(rootURL: root.appendingPathComponent("library"))
            let first = try await importPhoto(library, seed: 0)
            let second = try await importPhoto(library, seed: 1)
            // Explicit order intentionally differs from ledger/import chronology.
            let sources = [second, first]
            var budget = ResearchEvidenceBudget()
            budget.maxAssets = 2; budget.maxOriginalBytes = 1_024 * 1_024
            budget.maxFrames = 2; budget.maxPayloadBytes = 1_024 * 1_024
            let package = try await ResearchEvidencePackageBuilder(baseURL: root, store: library, budget: budget, revision: revision)
                .build(selectedIDs: sources.map(\.id))
            let payload = try await package.checkedPayload(selectedIDs: sources.map(\.id), store: library)
            return Fixture(root: root, library: library, sources: sources, budget: budget, package: package, payload: payload)
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
    }

    private func importPhoto(_ store: FileRawAssetStore, seed: Int) async throws -> RawAsset {
        let context = try #require(CGContext(data: nil, width: 80, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(srgbRed: seed == 0 ? 1 : 0, green: seed == 0 ? 0 : 1, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 80, height: 60))
        let image = try #require(context.makeImage()), data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw ResearchAdmissionError.inaccessible }
        let bytes = data as Data
        let workspace = try await store.beginImport(), name = "synthetic-receipt-\(seed).jpg"
        try bytes.write(to: workspace.directory.appendingPathComponent(name))
        let captured = Date(timeIntervalSince1970: 1_700_000_000 + Double(seed) * 86_400)
        let prepared = PreparedRawAsset(id: UUID(), source: .photoLibraryTest, kind: .photo,
            importedAt: captured.addingTimeInterval(3_600), capturedAt: captured, captureTimeTrust: .photoLibraryAsset,
            captureTimeZoneIdentifier: "Asia/Shanghai", captureUTCOffsetMinutes: 480, captureTimeZoneSource: .importDeviceFallback,
            sourceAssetIdentifier: "synthetic-local-id-\(seed)",
            location: .init(latitude: 30 + Double(seed), longitude: 120 + Double(seed), altitudeMeters: 10,
                            horizontalAccuracyMeters: 3, source: .photoLibraryAsset),
            localDay: LocalDay(date: captured, timeZone: TimeZone(secondsFromGMT: 8 * 3_600)!),
            durationSeconds: nil, pixelWidth: 80, pixelHeight: 60, fileSizeBytes: Int64(bytes.count),
            contentSHA256: PinnedResearchSchema.digest(bytes), selectionOrder: seed, stagedFilename: name)
        let receipt = try await store.commitImport([prepared], from: workspace)
        return try #require(receipt.importedAssets.first)
    }

    private func receiptURL(root: URL, hash: String) -> URL {
        root.appendingPathComponent("ResearchEvidenceReceiptsV1").appendingPathComponent("receipt-" + hash + ".json")
    }
    private func ledgerURL(_ root: URL) -> URL { root.appendingPathComponent("library/raw-asset-ledger.json") }

    private func receiptObject(_ url: URL) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    /// Mutate only this test's own temporary JSON. Not an archived fixture rewrite.
    private func changeReceipt(_ url: URL, path: [String], value: Any) throws {
        func replace(_ original: Any, _ path: ArraySlice<String>) throws -> Any {
            guard let key = path.first else { return value }
            if var values = original as? [Any], let index = Int(key) {
                guard values.indices.contains(index) else { throw ResearchAdmissionError.invalid("test mutation index") }
                values[index] = try replace(values[index], path.dropFirst()); return values
            }
            guard var object = original as? [String: Any], let nested = object[key] else {
                throw ResearchAdmissionError.invalid("test mutation path")
            }
            object[key] = try replace(nested, path.dropFirst())
            return object
        }
        let original = try receiptObject(url)
        let changed = try replace(original, path[...])
        try JSONSerialization.data(withJSONObject: changed, options: [.sortedKeys]).write(to: url)
    }

    private func replaceWithLink(_ path: URL, target: URL, hard: Bool) throws {
        try FileManager.default.moveItem(at: path, to: target)
        if hard { try FileManager.default.linkItem(at: target, to: path) }
        else { try FileManager.default.createSymbolicLink(at: path, withDestinationURL: target) }
    }
}

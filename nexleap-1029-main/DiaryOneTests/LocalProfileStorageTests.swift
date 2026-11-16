import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import DiaryOneInternal

struct LocalProfileStorageTests {
    @Test func absentProfileUsesInitialAndOneRecordPersistsBothFields() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileLocalProfileStore(rootURL: root)
        #expect(try await store.load() == .initial)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("profile.json").path))
        let avatar = try imageData()
        let name = "  Gordon 中文 👨‍👩‍👧‍👦  "
        let saved = try await store.save(displayName: name, avatarJPEG: avatar, expectedVersion: 0)
        #expect(saved == LocalProfileSnapshot(version: 1, displayName: name, avatarJPEG: avatar))
        #expect(try await FileLocalProfileStore(rootURL: root).load() == saved)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: root.path)) == ["profile.json", ".write-lock"])
        #expect(try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func removingAvatarUpdatesOneRecordWithoutRetainingOldImageHistory() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileLocalProfileStore(rootURL: root)
        let avatar = try imageData()
        _ = try await store.save(displayName: "Before", avatarJPEG: avatar, expectedVersion: 0)
        let next = try await store.save(displayName: "After", avatarJPEG: nil, expectedVersion: 1)
        #expect(next == LocalProfileSnapshot(version: 2, displayName: "After", avatarJPEG: nil))
        #expect(try await FileLocalProfileStore(rootURL: root).load() == next)
        let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("profile.json"))) as? [String: Any])
        #expect(object["avatarJPEG"] == nil)
        #expect(object["revisions"] == nil)
        #expect(object["history"] == nil)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: root.path)) == ["profile.json", ".write-lock"])
    }

    @Test func validationAndStaleWritesDoNotChangeSavedBytes() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileLocalProfileStore(rootURL: root)
        _ = try await store.save(displayName: "Original", avatarJPEG: try imageData(), expectedVersion: 0)
        let path = root.appendingPathComponent("profile.json")
        let original = try Data(contentsOf: path)
        for name in ["", " \n\t ", String(repeating: "a", count: LocalProfileRules.maximumNameUTF8Bytes + 1),
                     String(repeating: "中", count: LocalProfileRules.maximumNameUTF8Bytes / 3 + 1)] {
            await #expect(throws: LocalProfileStoreError.invalidName) {
                _ = try await store.save(displayName: name, avatarJPEG: nil, expectedVersion: 1)
            }
        }
        for version in [-1, 0, Int.max] {
            await #expect(throws: LocalProfileStoreError.conflict) {
                _ = try await store.save(displayName: "Stale", avatarJPEG: nil, expectedVersion: version)
            }
        }
        #expect(try Data(contentsOf: path) == original)
    }

    @Test func malformedWrongTypeOversizedAndOversizedGeometryAvatarsAreRejected() async throws {
        let store = PreviewLocalProfileStore()
        let valid = try imageData()
        let invalid = [Data(), Data([0xff, 0xd8, 0xff, 0xd9]), Data(valid.dropLast()),
                       try imageData(type: .png), try imageData(width: 513, height: 32),
                       try imageData(width: 32, height: 513),
                       Data(repeating: 0, count: LocalProfileRules.maximumAvatarBytes + 1)]
        for avatar in invalid {
            await #expect(throws: LocalProfileStoreError.invalidAvatar) {
                _ = try await store.save(displayName: "Valid", avatarJPEG: avatar, expectedVersion: 0)
            }
        }
        #expect(await store.load() == .initial)
    }

    @Test func nameAndGeometryBoundariesAreAcceptedAndPreviewUsesTheSameVersionRules() async throws {
        let store = PreviewLocalProfileStore()
        let name = String(repeating: "x", count: LocalProfileRules.maximumNameUTF8Bytes)
        let avatar = try imageData(width: 512, height: 512)
        let saved = try await store.save(displayName: name, avatarJPEG: avatar, expectedVersion: 0)
        #expect(saved.version == 1)
        #expect(saved.displayName == name)
        #expect(saved.avatarJPEG == avatar)
        await #expect(throws: LocalProfileStoreError.conflict) {
            _ = try await store.save(displayName: "Stale", avatarJPEG: nil, expectedVersion: 0)
        }
        #expect(await store.load() == saved)
    }

    @Test func failedAtomicWritePreservesBothPreviouslySavedFields() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = FileLocalProfileStore(rootURL: root)
        let saved = try await first.save(displayName: "Before", avatarJPEG: try imageData(), expectedVersion: 0)
        let path = root.appendingPathComponent("profile.json")
        let original = try Data(contentsOf: path)
        let failing = FileLocalProfileStore(rootURL: root) { _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        await #expect(throws: LocalProfileStoreError.inaccessible) {
            _ = try await failing.save(displayName: "After", avatarJPEG: nil, expectedVersion: 1)
        }
        #expect(try Data(contentsOf: path) == original)
        #expect(try await FileLocalProfileStore(rootURL: root).load() == saved)
    }

    @Test func twoIndependentStoresCannotBothSaveTheSameRevisionOrMixFields() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = FileLocalProfileStore(rootURL: root), second = FileLocalProfileStore(rootURL: root)
        let red = try imageData(red: 1), blue = try imageData(red: 0)
        let outcomes = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
            for (store, name, avatar) in [(first, "First", red), (second, "Second", blue)] {
                group.addTask {
                    do { _ = try await store.save(displayName: name, avatarJPEG: avatar, expectedVersion: 0); return true }
                    catch { return false }
                }
            }
            var values: [Bool] = []
            for await value in group { values.append(value) }
            return values
        }
        #expect(outcomes.filter { $0 }.count == 1)
        let saved = try await first.load()
        #expect(saved == LocalProfileSnapshot(version: 1, displayName: "First", avatarJPEG: red)
            || saved == LocalProfileSnapshot(version: 1, displayName: "Second", avatarJPEG: blue))
    }

    @Test(arguments: [0, 1, 2, 3, 4, 5])
    func corruptUnknownOrOversizedRecordsFailClosedWithoutOverwrite(_ variant: Int) async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileLocalProfileStore(rootURL: root)
        _ = try await store.save(displayName: "Original", avatarJPEG: nil, expectedVersion: 0)
        let path = root.appendingPathComponent("profile.json")
        let bytes: Data
        switch variant {
        case 0: bytes = Data("broken JSON".utf8)
        case 1: bytes = Data("{\"schemaVersion\":2}".utf8)
        case 2: bytes = Data("{\"schemaVersion\":1,\"version\":0,\"displayName\":\"Valid\"}".utf8)
        case 3: bytes = Data("{\"schemaVersion\":1,\"version\":1,\"displayName\":\" \"}".utf8)
        case 4: bytes = Data("{\"schemaVersion\":1,\"version\":1,\"displayName\":\"Valid\",\"avatarJPEG\":\"eA==\"}".utf8)
        default: bytes = Data(repeating: 0x20, count: FileLocalProfileStore.maximumRecordBytes + 1)
        }
        try bytes.write(to: path, options: .atomic)
        let expected: LocalProfileStoreError = variant == 1 ? .unsupportedSchema : .corrupt
        await #expect(throws: expected) { _ = try await store.load() }
        await #expect(throws: expected) {
            _ = try await store.save(displayName: "Do not overwrite", avatarJPEG: nil, expectedVersion: 0)
        }
        #expect(try Data(contentsOf: path) == bytes)
    }

    @Test func versionOverflowIsAConflictWithoutOverwriting() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileLocalProfileStore(rootURL: root)
        _ = try await store.load()
        let path = root.appendingPathComponent("profile.json")
        let bytes = Data("{\"schemaVersion\":1,\"version\":\(Int.max),\"displayName\":\"Original\"}".utf8)
        try bytes.write(to: path)
        #expect(try await store.load().version == Int.max)
        await #expect(throws: LocalProfileStoreError.conflict) {
            _ = try await store.save(displayName: "Overflow", avatarJPEG: nil, expectedVersion: Int.max)
        }
        #expect(try Data(contentsOf: path) == bytes)
    }

    @Test(arguments: [false, true])
    func unreadableRecordOrRootNeverFallsBackToInitial(_ rootIsFile: Bool) async throws {
        let parent = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let root = parent.appendingPathComponent("Profile")
        if rootIsFile {
            try Data("not a directory".utf8).write(to: root)
        } else {
            try FileManager.default.createDirectory(at: root.appendingPathComponent("profile.json"), withIntermediateDirectories: true)
        }
        let store = FileLocalProfileStore(rootURL: root)
        await #expect(throws: LocalProfileStoreError.inaccessible) { _ = try await store.load() }
        await #expect(throws: LocalProfileStoreError.inaccessible) {
            _ = try await store.save(displayName: "Do not replace", avatarJPEG: nil, expectedVersion: 0)
        }
    }

    @Test(arguments: ["profile.json", ".write-lock"])
    func symlinksAreNotFollowedOrOverwritten(_ filename: String) async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let destination = root.appendingPathComponent("sentinel.json")
        let bytes = Data("private sentinel".utf8)
        try bytes.write(to: destination)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent(filename), withDestinationURL: destination)
        let store = FileLocalProfileStore(rootURL: root)
        await #expect(throws: LocalProfileStoreError.inaccessible) { _ = try await store.load() }
        await #expect(throws: LocalProfileStoreError.inaccessible) {
            _ = try await store.save(displayName: "Do not follow", avatarJPEG: nil, expectedVersion: 0)
        }
        #expect(try Data(contentsOf: destination) == bytes)
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("DiaryOneTests-LocalProfile-\(UUID().uuidString)")
    }

    private func imageData(width: Int = 16, height: Int = 16, red: CGFloat = 1, type: UTType = .jpeg) throws -> Data {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(srgbRed: red, green: 0.2, blue: 1 - red, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }
}

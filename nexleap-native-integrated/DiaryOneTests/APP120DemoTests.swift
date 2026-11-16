import Testing
import AVFoundation
import UIKit
@testable import DiaryOneInternal

@Suite(.serialized) @MainActor struct APP120DemoTests {
    private func catalog() throws -> NexleapDemoCatalog { try #require(NexleapDemoCatalog.bundled) }
    @Test func originalsAndPhotosBelongToTheApprovedDemoChapters() throws {
        let c = try catalog()
        let approved: Set<String> = ["hiking", "cycling", "citywalk", "sea-fishing", "gardening", "paper-craft"]
        #expect(Set(c.chapters.map(\.id)) == approved)
        #expect(c.originals.count == approved.count)
        #expect(Set(c.originals.map(\.id)) == Set(approved.map { $0 + "-video-01" }))
        #expect(c.originals.allSatisfy { $0.group == "demo1029" && $0.kind == "video" })

        let data = try Data(contentsOf: c.file("chapter-manifest.json"))
        let pack = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(pack["demoOnly"] as? Bool == true)
        let chapters = try #require(pack["chapters"] as? [[String: Any]])
        var listedPhotos = Set<URL>()
        for chapter in chapters {
            let materials = try #require(chapter["materials"] as? [[String: Any]])
            for asset in materials {
                #expect(asset["capturedAt"] == nil)
                let width = try #require(asset["width"] as? Int)
                let height = try #require(asset["height"] as? Int)
                #expect(width > 0 && height > width)
                if asset["type"] as? String == "photo" {
                    let path = try #require(asset["src"] as? String)
                    listedPhotos.insert(c.file(path))
                }
            }
        }
        #expect(listedPhotos.count == 12)
        #expect(c.generatedPhotos.count == listedPhotos.count)
        #expect(Set(c.generatedPhotos.map(\.url)) == listedPhotos)
        #expect(c.generatedPhotos.allSatisfy { FileManager.default.isReadableFile(atPath: $0.url.path) })
    }
    @Test func stagedDaysContainTheirOwnChaptersAndDistinctBodyItems() async throws {
        let c = try catalog()
        let expectedDays: [String: Set<String>] = [
            "2026-08-16": ["hiking", "cycling", "citywalk"],
            "2026-08-15": ["sea-fishing"],
            "2026-08-14": ["gardening"],
            "2026-08-13": ["paper-craft"]
        ]
        #expect(c.diaryDays.map(\.id) == expectedDays.keys.sorted(by: >))
        #expect(c.chapters.count == 6)
        for day in c.diaryDays {
            let ids = day.items.compactMap { item -> String? in
                if case .chapter(let chapter) = item { return chapter.id }
                return nil
            }
            #expect(day.isDemo)
            let expected = try #require(expectedDays[day.id])
            #expect(day.items.count == expected.count)
            #expect(Set(ids) == expected)
        }
        for chapter in c.chapters {
            let detail = try #require(try await c.detail(for: chapter.reference))
            #expect(detail.isDemo && detail.media.count == 5)
            #expect(Set(detail.media.map(\.id)).count == detail.media.count)
            let hero = try #require(detail.heroLoopURL)
            for item in detail.media {
                let url = try #require(item.url)
                #expect(url != hero)
                #expect(FileManager.default.isReadableFile(atPath: url.path))
            }
        }
    }
    @Test func loopsHaveRealVideoSilentTracksAndCorrectLength() async throws {
        let c = try catalog()
        #expect(c.chapters.count == 6)
        for chapter in c.chapters {
            let detail = try #require(try await c.detail(for: chapter.reference))
            let hero = try #require(detail.heroLoopURL)
            try await checkSilentPortraitClip(hero, seconds: 2)
            let live = detail.media.filter { $0.presentationKind == .live }
            #expect(live.count == 2)
            for item in live {
                let url = try #require(item.url)
                try await checkSilentPortraitClip(url, seconds: 3)
            }
        }
    }
    private func checkSilentPortraitClip(_ url: URL, seconds: Double) async throws {
        let asset = AVURLAsset(url: url)
        #expect(abs(try await asset.load(.duration).seconds - seconds) < 0.1)
        #expect(try await asset.loadTracks(withMediaType: .audio).isEmpty)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let display = size.applying(transform)
        #expect(abs(display.height) > abs(display.width))
    }
    @Test func originalVideosKeepDurationAndOrientation() async throws {
        let c=try catalog()
        for item in c.originals {
            let asset=AVURLAsset(url:c.file(item.file))
            #expect(abs(try await asset.load(.duration).seconds-(item.duration ?? 0)) < 0.05)
            let track=try #require(try await asset.loadTracks(withMediaType:.video).first)
            let size=try await track.load(.naturalSize)
            #expect(size.height > size.width)
        }
    }
    @Test func notesAndStarsPersistSeparatelyAndSearchUsesNotes() async throws {
        let c=try catalog(), root=FileManager.default.temporaryDirectory.appendingPathComponent("APP120-"+UUID().uuidString)
        let first=DemoLibrarySession(catalog:c,root:root), ref=c.chapters[0].reference
        _ = try await first.notes.save("A little adventure with marmalade",for:ref,expectedVersion:0)
        first.toggleStar("canal")
        let reopened=DemoLibrarySession(catalog:c,root:root)
        #expect(reopened.starredIDs.contains("canal"))
        #expect(try await reopened.notes.load(for:ref).text == "A little adventure with marmalade")
        let source=DemoChapterSearchSource(catalog:c,notes:reopened.notes)
        let snapshot=try await source.snapshot()
        #expect(snapshot.documents.count == 6)
        #expect(snapshot.documents.contains { $0.texts.contains { $0.text.contains("marmalade") } })
        #expect(snapshot.documents.contains { $0.texts.contains { $0.text.contains("咖啡") } })
    }
    @Test func photoShareReallyWritesPortraitFile() async throws {
        let photos = try catalog().generatedPhotos
        #expect(!photos.isEmpty)
        for photo in photos {
            let original = try #require(UIImage(contentsOfFile: photo.url.path)?.cgImage)
            let url = try await DemoExportService.export(photo)
            try #require(url != photo.url)
            defer { try? FileManager.default.removeItem(at: url) }
            let exported = try #require(UIImage(contentsOfFile: url.path)?.cgImage)
            #expect(exported.width == original.width)
            #expect(exported.height == original.height)
            #expect(exported.height > exported.width)
        }
    }
    @Test func videoShareReallyWritesPlayableFullLengthFile() async throws {
        let c=try catalog(), original=try #require(c.originals.first)
        let url=try await DemoExportService.export(.init(url:c.file(original.file),kind:.video))
        let output=AVURLAsset(url:url)
        #expect(abs(try await output.load(.duration).seconds-(original.duration ?? 0)) < 0.1)
        #expect(try await output.loadTracks(withMediaType:.video).count == 1)
    }
}

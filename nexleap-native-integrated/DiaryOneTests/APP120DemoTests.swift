import Testing
import AVFoundation
import UIKit
@testable import DiaryOneInternal

@Suite(.serialized) @MainActor struct APP120DemoTests {
    private func catalog() throws -> NexleapDemoCatalog { try #require(NexleapDemoCatalog.bundled) }
    @Test func onlyApprovedOriginalsAndThreeGeneratedThemes() throws {
        let c = try catalog()
        #expect(c.originals.count == 20)
        #expect(c.originals.allSatisfy { $0.group == "1" && $0.kind == "video" })
        #expect(Set(c.originals.map(\.id)).count == 20)
        #expect(c.generatedPhotos.count == 9)
        for media in c.generatedPhotos { #expect(FileManager.default.fileExists(atPath: media.url.path)) }
        let json = try JSONSerialization.jsonObject(with:Data(contentsOf:c.file("manifest.json"))) as! [String:Any]
        for asset in json["assets"] as! [[String:Any]] {
            #expect((asset["source"] as! String).hasPrefix("1/"))
            #expect((asset["height"] as! Int) > (asset["width"] as! Int))
            // Never invent capture timestamps from a fictional demo date.
            #expect(asset["capturedAt"] == nil)
        }
        #expect(!FileManager.default.fileExists(atPath:c.file("2").path))
        #expect(!FileManager.default.fileExists(atPath:c.file("3").path))
    }
    @Test func threeDaysSixChaptersAndDistinctBodyItems() async throws {
        let c = try catalog()
        #expect(c.diaryDays.count == 3); #expect(c.chapters.count == 6)
        #expect(c.diaryDays.allSatisfy { $0.isDemo })
        for chapter in c.chapters {
            let detail = try #require(try await c.detail(for:chapter.reference))
            #expect(detail.isDemo && detail.media.count == 3)
            #expect(Set(detail.media.map(\.id)).count == 3)
            #expect(detail.heroLoopURL == nil ? chapter.generated : !chapter.generated)
            for item in detail.media { #expect(FileManager.default.fileExists(atPath:try #require(item.url).path)) }
            if chapter.generated { #expect(detail.media.allSatisfy { $0.kind == .photo && $0.captureLabel == nil }) }
        }
    }
    @Test func loopsHaveRealVideoSilentTracksAndCorrectLength() async throws {
        let c=try catalog()
        for prefix in ["fishing","city","studio"] {
            for (suffix,seconds) in [("Hero",2.0),("Live1",3.0),("Live2",5.0)] {
                let asset=AVURLAsset(url:c.file(prefix+suffix+".mp4"))
                #expect(abs(try await asset.load(.duration).seconds-seconds) < 0.1)
                #expect(try await asset.loadTracks(withMediaType:.audio).isEmpty)
                let track=try #require(try await asset.loadTracks(withMediaType:.video).first)
                let size=try await track.load(.naturalSize)
                #expect(size.height > size.width)
            }
        }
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
        let c=try catalog(), url=try await DemoExportService.export(c.generatedPhotos[0])
        let image=try #require(UIImage(contentsOfFile:url.path))
        #expect(image.size == CGSize(width:1080,height:1440))
        #expect((try Data(contentsOf:url)).count > 10000)
    }
    @Test func videoShareReallyWritesPlayableFullLengthFile() async throws {
        let c=try catalog(), original=try #require(c.originals.first)
        let url=try await DemoExportService.export(.init(url:c.file(original.file),kind:.video))
        let output=AVURLAsset(url:url)
        #expect(abs(try await output.load(.duration).seconds-(original.duration ?? 0)) < 0.1)
        #expect(try await output.loadTracks(withMediaType:.video).count == 1)
    }
}

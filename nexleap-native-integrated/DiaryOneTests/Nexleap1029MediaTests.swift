import AVFoundation
import Foundation
import Testing
import UIKit
@testable import DiaryOneInternal

@MainActor struct Nexleap1029MediaTests {
    @Test func portraitOverlayKeepsSourceRatioWhenHeightIsConstrained() {
        for bounds in [CGSize(width: 398, height: 650), CGSize(width: 343, height: 420), CGSize(width: 430, height: 240)] {
            let size = DemoLayoutMetrics.mediaSize(aspectRatio: 9.0 / 16.0, within: bounds)
            #expect(abs(size.width / size.height - 9.0 / 16.0) < 0.0001)
            #expect(size.width <= bounds.width && size.height <= bounds.height)
            #expect(abs(size.width - bounds.width) < 0.01 || abs(size.height - bounds.height) < 0.01)
        }
        let landscape = DemoLayoutMetrics.mediaSize(aspectRatio: 16.0 / 9.0, within: CGSize(width: 390, height: 600))
        #expect(abs(landscape.width / landscape.height - 16.0 / 9.0) < 0.0001)
        #expect(DemoLayoutMetrics.mediaSize(aspectRatio: .nan, within: .zero) == .zero)
    }
    @Test func fixturePlacesRemainPresentationOnlyAndExistingReferencesStayStable() throws {
        let catalog = try #require(NexleapDemoCatalog.bundled)
        for chapter in catalog.chapters {
            #expect(catalog.summary(chapter).locationLabel?.isEmpty == false)
            #expect(chapter.reference == NexleapDemoCatalog.reference(chapter.id, day: chapter.storageDay ?? chapter.day))
        }
        #expect(catalog.diaryDays.map(\.id) == ["2026-08-16", "2026-08-15", "2026-08-14", "2026-08-13"])
        let sea = try #require(catalog.chapters.first { $0.id == "sea-fishing" })
        #expect(sea.day == "2026-08-15")
        #expect(sea.reference == NexleapDemoCatalog.reference("sea-fishing", day: "2026-08-19"))
        #expect(catalog.chapters.contains { $0.id == "paper-craft" })
        #expect(!catalog.chapters.contains { $0.id == "model-making" })
        #expect(DemoCopy.chinese("Old town") == "老城区")
        for (english, chinese) in catalog.translations {
            #expect(!chinese.isEmpty)
            #expect(DemoCopy.chinese(english) == chinese)
        }
    }
    @Test func stagedDaysPageWithoutRepeatingAnotherDaysRecap() async throws {
        let original = try #require(NexleapDemoCatalog.bundled)
        var pack = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: original.file("chapter-manifest.json"))) as? [String: Any])
        let first = try #require((pack["chapters"] as? [[String: Any]])?.first)
        var chapters: [[String: Any]] = []
        for index in 0..<7 {
            var chapter = first
            chapter["id"] = "test-\(index)"
            chapter["demoPresentation"] = ["day": "2026-08-\(16 - index / 2)", "time": index % 2 == 0 ? "08:00" : "16:30", "place": ["en": "Test trail", "zh": "测试步道"]]
            chapters.append(chapter)
        }
        pack["chapters"] = chapters
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: pack).write(to: folder.appendingPathComponent("chapter-manifest.json"))
        let catalog = NexleapDemoCatalog(root: folder)
        #expect(catalog.diaryDays.count == 4)
        #expect(catalog.diaryDays.map(\.id) == ["2026-08-16", "2026-08-15", "2026-08-14", "2026-08-13"])
        #expect(catalog.diaryDays.allSatisfy { $0.recap == nil })
        #expect(try await catalog.overview().todayID == "2026-08-16")
        let page = try await catalog.history(before: nil, limit: 2)
        #expect(page.days.map(\.id) == ["2026-08-15", "2026-08-14"])
        let last = try await catalog.history(before: page.nextCursor, limit: 2)
        #expect(last.days.map(\.id) == ["2026-08-13"])
        #expect(last.nextCursor == nil)
    }
    @Test func packagedPOVDemoUsesReadableTypedAssetsAndNoAha() async throws {
        let catalog = try #require(NexleapDemoCatalog.bundled)
        #expect(catalog.chapters.count == 6) // Fixture inventory, not a product limit.
        #expect(catalog.diaryDays.allSatisfy { day in day.items.allSatisfy { if case .chapter = $0 { return true }; return false } })
        for chapter in catalog.chapters {
            let detail = try #require(try await catalog.detail(for: chapter.reference))
            #expect(detail.media.count == 5) // Approved pack: 2 Live, 2 photos, 1 explicit video.
            #expect(detail.media.filter { $0.presentationKind == .live }.count == 2)
            #expect(detail.media.filter { $0.presentationKind == .photo }.count == 2)
            #expect(detail.media.filter { $0.presentationKind == .video }.count == 1)
            let hero = try #require(detail.heroLoopURL)
            #expect(FileManager.default.isReadableFile(atPath: hero.path))
            let home = catalog.summary(chapter)
            #expect(home.heroLoopURL == hero) // Same asset role; no new algorithm output.
            let preview = try #require(home.previewText)
            #expect(preview.count < home.story.count)
            #expect(!DemoCopy.chinese(preview).isEmpty)
            let heroAsset = AVURLAsset(url: hero)
            let heroDuration = try await heroAsset.load(.duration).seconds
            #expect(abs(heroDuration - 2) < 0.1)
            for material in detail.media {
                let url = try #require(material.url)
                #expect(FileManager.default.isReadableFile(atPath: url.path))
                let poster = try #require(material.posterURL)
                #expect(FileManager.default.isReadableFile(atPath: poster.path))
                if material.kind == .originalVideo {
                    let asset = AVURLAsset(url: url)
                    #expect(try await asset.load(.isPlayable))
                    let duration = try await asset.load(.duration).seconds
                    #expect(abs(duration - (material.durationSeconds ?? -1)) < 0.1)
                }
            }
        }
        #expect(catalog.originals.allSatisfy { $0.captureOrigin == "manual-demo-fixture" })
    }
    @Test func chapterLoopElectionHasOneWinnerAndDropsOffscreenClips() {
        let loops = ChapterLoopCoordinator()
        loops.update("hero", visibleFraction: 0.8)
        loops.update("live-a", visibleFraction: 0.6)
        #expect(loops.selectedID == "hero")
        loops.update("hero", visibleFraction: 0.1)
        #expect(loops.selectedID == "live-a")
        loops.update("live-b", visibleFraction: 0.9)
        #expect(loops.selectedID == "live-b")
        loops.remove("live-b")
        #expect(loops.selectedID == "live-a")
        loops.update("live-a", visibleFraction: 0)
        #expect(loops.selectedID == nil)
        loops.update("live-a", visibleFraction: 0.8)
        loops.update("live-b", visibleFraction: 0.81)
        #expect(loops.selectedID == "live-a") // Prevent near-boundary scroll flicker.
        loops.update("live-b", visibleFraction: 0.85)
        #expect(loops.selectedID == "live-b")
        loops.update("live-b", visibleFraction: .nan)
        #expect(loops.selectedID == "live-a")
        loops.remove("live-a")
        #expect(loops.selectedID == nil)
    }
    @Test func recapIsASeparatePrebuiltSilentThirtySecondFixture() async throws {
        let catalog = try #require(NexleapDemoCatalog.bundled)
        let recap = try #require(catalog.diaryDays.first(where: { $0.id == "2026-08-16" })?.recap)
        #expect(recap.chapterCount == 3)
        let asset = AVURLAsset(url: recap.media.url)
        #expect(abs(try await asset.load(.duration).seconds - 30) < 0.1)
        #expect(try await asset.loadTracks(withMediaType: .audio).isEmpty)
    }
    @Test func demoNotesAndStarsAreIsolatedBySessionAndPersistWithinOneSession() async throws {
        let catalog = try #require(NexleapDemoCatalog.bundled)
        let reference = try #require(catalog.chapters.first?.reference)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Nexleap1029Isolation-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let firstRoot = root.appendingPathComponent("session-a")
        let first = DemoLibrarySession(catalog: catalog, root: firstRoot)
        let second = DemoLibrarySession(catalog: catalog, root: root.appendingPathComponent("session-b"))
        _ = try await first.notes.save("Remember this view.", for: reference, expectedVersion: 0)
        first.toggleStar(reference.chapterID)
        #expect(try await second.notes.load(for: reference).text == nil)
        #expect(second.starredIDs.isEmpty)
        let reloaded = DemoLibrarySession(catalog: catalog, root: firstRoot)
        #expect(try await reloaded.notes.load(for: reference).text == "Remember this view.")
        #expect(reloaded.starredIDs.contains(reference.chapterID))
    }
    @Test func approvedWordmarkHasTransparentMatAndVisibleUnchangedInk() throws {
        let image = try #require(NexleapOneArtwork.white?.cgImage)
        let context = try #require(CGContext(data: nil, width: image.width, height: image.height,
                                            bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let alpha = (0..<(image.width * image.height)).map { bytes[$0 * 4 + 3] }
        #expect(alpha[0] == 0) // The old rectangular black mat must be transparent.
        #expect(alpha.filter { $0 == 0 }.count > alpha.count / 2)
        #expect(alpha.filter { $0 > 200 }.count > alpha.count / 5)
    }
    @Test func cyclingSourceDecodesRealFramesAndUsesExplicitApprovedPoster() async throws {
        let catalog = try #require(NexleapDemoCatalog.bundled)
        let capture = try #require(catalog.capturedByYou.first { $0.id == "cycling-video-01" })
        #expect(capture.poster?.kind == .photo)
        #expect(capture.poster?.url.lastPathComponent == "video-01-poster.jpg")
        let media = try #require(capture.media)
        #expect(media.kind == .video) // JPEG is a poster, not a substituted player.
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: media.url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 320, height: 320)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        for seconds in [0.0, 2.0, 9.0] {
            let result = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600))
            let context = try #require(CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128,
                                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(result.image, in: CGRect(x: 0, y: 0, width: 32, height: 32))
            let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            let values = (0..<1024).map { Int(bytes[$0 * 4]) + Int(bytes[$0 * 4 + 1]) + Int(bytes[$0 * 4 + 2]) }
            #expect((values.max() ?? 0) - (values.min() ?? 0) > 64)
        }
    }
}

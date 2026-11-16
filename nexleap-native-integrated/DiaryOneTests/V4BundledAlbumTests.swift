import XCTest
@testable import DiaryOneInternal

final class V4BundledAlbumTests: XCTestCase {
    private let scope = "f273f3dc-a3a9-487d-9f8a-49bde7502f2c"
    private func repository(album: V4BundledAlbum, now: String) throws -> V4ChapterRepository {
        let date = try XCTUnwrap(LocalDay(rawValue: now).date(in: .current))
        return V4ChapterRepository(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            scope: scope, fixedNow: date, bundledAlbum: album)
    }

    func testInternalResourcesReopenOriginalChaptersThroughLife() async throws {
        XCTAssertNil(V4BundledAlbum.load(for: UUID().uuidString))
        let album = try XCTUnwrap(V4BundledAlbum.load(for: scope))
        let repo = try repository(album: album, now: album.day)
        let overview = try await repo.overview()
        XCTAssertEqual(overview.calendarActivities[album.day], .memory)
        XCTAssertEqual(overview.today.items.count, 6)
        let expectedSizes = [3, 4, 5, 5, 5, 5]
        for (i, item) in overview.today.items.enumerated() {
            guard case let .chapter(chapter) = item else { return XCTFail("Expected chapter") }
            let ref = try XCTUnwrap(chapter.reference)
            let loaded = try await repo.detail(for: ref)
            let detail = try XCTUnwrap(loaded)
            XCTAssertEqual(detail.aiStory, chapter.story)
            XCTAssertEqual(detail.media.count, expectedSizes[i])
            for media in detail.media {
                XCTAssertEqual(media.presentationKind, .live)
                let movie = try XCTUnwrap(media.url)
                let poster = try XCTUnwrap(media.posterURL)
                XCTAssertTrue(FileManager.default.isReadableFile(atPath: movie.path))
                XCTAssertTrue(FileManager.default.isReadableFile(atPath: poster.path))
            }
            if i == 1 {
                XCTAssertEqual(chapter.title, "歌剧院与环形码头")
                XCTAssertEqual(detail.heroMedia?.url.lastPathComponent, "F013.jpg")
                XCTAssertEqual(detail.media.first?.id, "F006")
            }
        }
        let revisions = try await repo.acceptedRevisions()
        XCTAssertTrue(revisions.isEmpty)
        let search = try await repo.snapshot()
        XCTAssertEqual(search.documents.count, 6)
    }

    func testLaterDatesRetainTheAlbumInCalendarAndPagedHistory() async throws {
        let album = try XCTUnwrap(V4BundledAlbum.load(for: scope))
        let repo = try repository(album: album, now: "2026-11-19")
        let overview = try await repo.overview()
        XCTAssertTrue(overview.today.items.isEmpty)
        XCTAssertEqual(overview.calendarActivities[album.day], .memory)
        let first = try await repo.history(before: nil, limit: 1)
        XCTAssertEqual(first.days.map(\.id), [album.day])
        let next = try await repo.history(before: album.day, limit: 1)
        XCTAssertTrue(next.days.isEmpty)
        let day = try await repo.day(id: album.day)
        XCTAssertEqual(day?.items.count, 6)
    }
}

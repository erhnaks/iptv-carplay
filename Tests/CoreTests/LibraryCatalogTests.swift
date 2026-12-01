import XCTest
@testable import HarborCore

final class LibraryCatalogTests: XCTestCase {
    func testFallbackPagesMatchFilteringWithoutLosingOrderOrBounds() throws {
        let rows = (0..<1203).map { id in
            Channel(id: 2000 - id, name: id.isMultiple(of: 3) ? "Café \(id)" : "Title \(id)", group: "Group \(id % 4)",
                    url: URL(string: "https://fixture.invalid/\(id).MKV?x=%2f"), categoryID: id.isMultiple(of: 2) ? "z" : "a")
        }
        let section = try LibrarySection(channels: rows, categories: [LibraryCategory(id: "alias", name: "Alias", count: 0, contentID: "z")])
        for category in [nil, "z", "alias", "missing"] as [String?] {
            for query in ["", "   ", " cafe ", "Group 2", "absent"] {
                let expected = try section.matching(categoryID: category, query: query)
                for offset in [-1, 0, 20, 500, 2000, Int.max] {
                    let page = try section.page(categoryID: category, query: query, offset: offset, limit: 20)
                    XCTAssertEqual(page.channels, Array(expected.dropFirst(min(max(0, offset), expected.count)).prefix(20)))
                    XCTAssertEqual(page.total, expected.count)
                    let end = min(max(0, offset), expected.count) + page.channels.count
                    XCTAssertEqual(page.nextOffset, end < expected.count ? end : nil)
                }
            }
        }
        XCTAssertEqual(try section.page(categoryID: nil, query: "", offset: 0, limit: Int.max).channels.count, 500)
        XCTAssertEqual(try section.page(categoryID: nil, query: "", offset: 0, limit: 0).channels.count, 1)
    }

    func testFallbackPageHonoursCancellation() async throws {
        let section = try LibrarySection(channels: [], categories: [])
        let task = Task {
            while !Task.isCancelled { await Task.yield() }
            return try section.page(categoryID: nil, query: "", offset: 0, limit: 20)
        }
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancelled page returned") } catch is CancellationError {}
    }

    func testLargeCatalogueCategoriesSearchAndKindsStayReachable() throws {
        let channels = (0..<65_536).map { id in
            Channel(id: id, name: "Title \(id)", group: id == 65_535 ? "Last group" : "News",
                    url: URL(string: "https://example.com/\(id).ts"), kind: id == 65_534 ? .movie : .live,
                    categoryID: id == 65_535 ? "last" : "news")
        }
        let sections = try LibraryCatalog.prepare(PlaylistImport(channels: channels, warningCount: 0), xtream: false)
        let live = try XCTUnwrap(sections[.live])
        XCTAssertEqual(live.channels.count, 65_535)
        XCTAssertEqual(try live.matching(categoryID: "last", query: "").map(\.id), [65_535])
        XCTAssertEqual(try live.matching(categoryID: nil, query: "Title 65535").map(\.id), [65_535])
        XCTAssertEqual(try live.matching(categoryID: "last", query: "News").count, 0)
        XCTAssertEqual(try live.matching(categoryID: "missing", query: "").count, 0)
        XCTAssertEqual(sections[.movie]?.channels.map(\.id), [65_534])
        XCTAssertEqual(sections[.series]?.channels.count, 0)
        XCTAssertEqual(live.categories.last?.name, "Last group")
    }

    func testDetectionOffersChoiceWithoutChangingOriginalLink() throws {
        let raw = "https://example.com/panel/get.php?username=demo&password=p%2Bss&output=m3u8&type=m3u_plus&token=keep"
        let input = try PlaylistInput(raw)
        XCTAssertEqual(input.m3u.url.absoluteString, raw)
        XCTAssertFalse(input.m3u.isXtream)
        XCTAssertEqual(input.suggestedXtream?.url.absoluteString, "https://example.com/panel")
        XCTAssertEqual(input.suggestedXtream?.xtream?.password, "p+ss")
        XCTAssertEqual(input.suggestedXtream?.xtream?.output, "m3u8")
        for raw in ["https://example.com/list.m3u", "https://example.com/get.php?username=a", "https://example.com/get.php?username=a&password=%20"] {
            XCTAssertNil(try PlaylistInput(raw).suggestedXtream)
        }
        XCTAssertThrowsError(try PlaylistInput("file:///private/list.m3u"))
    }

    func testArtworkUsesOnlyHTTPAndHTTPS() throws {
        let playlist = "#EXTM3U\n#EXTINF:-1 tvg-logo=\"https://example.com/logo.png\",Good\nhttps://example.com/1\n#EXTINF:-1 tvg-logo=\"file:///private/logo.png\",Bad\nhttps://example.com/2"
        let parsed = try PlaylistService.parse(Data(playlist.utf8), baseURL: URL(string: "https://example.com")!)
        XCTAssertEqual(parsed.channels[0].artworkURL?.absoluteString, "https://example.com/logo.png")
        XCTAssertNil(parsed.channels[1].artworkURL)
    }
}

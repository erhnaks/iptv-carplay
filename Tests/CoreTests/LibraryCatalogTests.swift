import XCTest
@testable import HarborCore

final class LibraryCatalogTests: XCTestCase {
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

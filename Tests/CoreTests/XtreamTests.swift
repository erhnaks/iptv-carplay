import XCTest
@testable import HarborCore

final class XtreamTests: XCTestCase {
    func connection() throws -> PlaylistConnection {
        try XtreamURLBuilder.connection(server: "https://example.com:8443/panel/player_api.php?old=value", username: "demo", password: "demo")
    }

    func testEndpointCleaningAndCredentialEncoding() throws {
        let connection = try XtreamURLBuilder.connection(server: "https://example.com/panel/get.php?discard=true", username: "u/+ name", password: "p&=+#/ü")
        XCTAssertEqual(connection.url.absoluteString, "https://example.com/panel")
        let url = try XtreamURLBuilder.api(connection, action: "get_live_streams")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        XCTAssertEqual(query.first { $0.name == "username" }?.value, "u/+ name")
        XCTAssertEqual(query.first { $0.name == "password" }?.value, "p&=+#/ü")
        XCTAssertTrue(url.absoluteString.contains("%2B"))
        let stream = try XtreamURLBuilder.stream(connection, kind: .live, id: "123", extension: ".TS")
        XCTAssertTrue(stream.absoluteString.contains("/panel/live/u%2F%2B%20name/"))
        XCTAssertTrue(stream.absoluteString.hasSuffix("/123.TS"))
    }

    func testPastedXtreamURLIsExplicitAndM3UPreservesOriginal() throws {
        let raw = "https://example.com/base/get.php?username=user&password=p%2Bss&output=m3u8&type=m3u_plus"
        let xtream = try XtreamURLBuilder.connection(server: raw, username: "", password: "")
        XCTAssertEqual(xtream.url.path, "/base")
        XCTAssertEqual(xtream.xtream?.password, "p+ss")
        XCTAssertEqual(xtream.xtream?.output, "m3u8")
        let m3u = try PlaylistService.connection(from: raw)
        XCTAssertFalse(m3u.isXtream)
        XCTAssertEqual(m3u.url.absoluteString, raw)
        XCTAssertThrowsError(try XtreamURLBuilder.connection(server: "https://example.com", username: "user", password: ""))
    }

    func testAuthenticationAndDeclaredOutput() throws {
        for (status, error) in [("Expired", PlaylistError.expired), ("Banned", .disabled), ("Inactive", .disabled)] {
            XCTAssertThrowsError(try XtreamService.validateAuthentication(["user_info": ["auth": 1, "status": status]])) {
                XCTAssertEqual($0 as? PlaylistError, error)
            }
        }
        for flag: Any in [0, 0.0, "0", "0.0", false, " false "] {
            XCTAssertThrowsError(try XtreamService.validateAuthentication(["user_info": ["auth": flag]]))
        }
        XCTAssertThrowsError(try XtreamService.validateAuthentication(["user_info": ["status": " Expired "]]))
        XCTAssertNoThrow(try XtreamService.validateAuthentication([:]))
        XCTAssertEqual(XtreamService.liveOutput(connection: try connection(), auth: ["user_info": ["allowed_output_formats": "m3u8, ts"]]), "m3u8")
        XCTAssertEqual(XtreamService.liveOutput(connection: try connection(), auth: ["server_info": ["live_container": ["m3u8"]]]), "m3u8")
    }

    func testCategoryOrderDuplicatesUnknownAndUncategorized() throws {
        let result = try XtreamService.catalog(streams: [
            ["stream_id": 1, "name": "News", "category_id": 7],
            ["stream_id": "2", "name": "Sport", "category_id": "8"],
            ["stream_id": 3, "name": "Missing", "category_id": "99"],
            ["stream_id": 4, "name": "Ungrouped"],
            ["stream_id": "1", "name": "Duplicate"]
        ], categories: [
            ["category_id": "8", "category_name": "Same"],
            ["category_id": 7, "category_name": "Same"],
            ["category_id": 8, "category_name": "Wrong duplicate"],
            ["category_name": "Missing ID"]
        ], connection: try connection(), kind: .live, output: "m3u8")
        XCTAssertEqual(result.channels.count, 5)
        XCTAssertEqual(result.warningCount, 2)
        XCTAssertEqual(result.categories.map(\.id), ["provider:8", "provider:7", "duplicate:10:provider:8:2", "provider-category:3", "provider:99", CategoryOrganizer.uncategorized])
        XCTAssertEqual(result.categories.map(\.count), [1, 1, 1, 0, 1, 2])
        XCTAssertEqual(result.channels[0].url?.path, "/panel/live/demo/demo/1.m3u8")
        XCTAssertNil(result.channels[2].group)
    }

    func testCarPlayHLSAlternativeRequiresProviderDeclarationAndPreservesSource() throws {
        let login = try connection()
        XCTAssertFalse(XtreamService.advertisesHLS(connection: login, auth: [:]))
        XCTAssertTrue(XtreamService.advertisesHLS(connection: login, auth: ["user_info": ["allowed_output_formats": ["ts", "m3u8"]]]))
        let streams: [[String: Any]] = [["stream_id": 1, "container_extension": "ts"],
            ["stream_id": 2, "direct_source": "https://cdn.example.com/original.ts"]]
        let live = try XtreamService.catalog(streams: streams, categories: [], connection: login, kind: .live, output: "ts", carPlayHLS: true)
        XCTAssertEqual(live.channels[0].url?.path, "/panel/live/demo/demo/1.ts")
        XCTAssertEqual(live.channels[0].carPlayURL?.path, "/panel/live/demo/demo/1.m3u8")
        XCTAssertEqual(live.channels[1].url?.absoluteString, "https://cdn.example.com/original.ts")
        XCTAssertNil(live.channels[1].carPlayURL)
        let unsupported = try XtreamService.catalog(streams: streams, categories: [], connection: login, kind: .live, output: "ts")
        XCTAssertNil(unsupported.channels[0].carPlayURL)
        let movies = try XtreamService.catalog(streams: [["stream_id": 3, "container_extension": "mkv"]], categories: [], connection: login, kind: .movie, output: nil, carPlayHLS: true)
        XCTAssertNil(movies.channels[0].carPlayURL)
    }

    func testVODDirectSourcesAndSeriesAreNotFakePlayableURLs() throws {
        let movie = try XtreamService.catalog(streams: [["stream_id": "7", "direct_source": "file:///etc/passwd", "container_extension": "mkv"]], categories: [], connection: try connection(), kind: .movie, output: nil)
        XCTAssertNil(movie.channels[0].url)
        XCTAssertEqual(movie.channels[0].provider?.originalURL, "file:///etc/passwd")
        let direct = try XtreamService.catalog(streams: [["stream_id": 9, "direct_source": "https://cdn.example.com/a.m3u8"]], categories: [], connection: try connection(), kind: .live, output: "ts")
        XCTAssertEqual(direct.channels[0].url?.host, "cdn.example.com")
        let series = try XtreamService.catalog(streams: [["series_id": "4", "name": "Show"]], categories: [], connection: try connection(), kind: .series, output: nil)
        XCTAssertEqual(series.channels[0].seriesID, "4")
        XCTAssertNil(series.channels[0].url)
    }

    func testEpisodesKeepProviderSeasonAndEpisodeOrder() throws {
        let data = Data(#"{"episodes":{"10":[{"id":9,"episode_num":1,"title":"Ten","container_extension":"mkv"}],"2":[{"id":"2","episode_num":"2","title":"Second","container_extension":"mp4"},{"id":1,"episode_num":1,"title":"First","container_extension":"m3u8"}]}}"#.utf8)
        let series = Channel(id: 0, name: "Show", group: nil, url: nil, kind: .series, seriesID: "4")
        let episodes = try XtreamService.decodeEpisodes(data, series: series, connection: connection())
        XCTAssertEqual(episodes.map(\.name), ["Ten", "Second", "First"])
        XCTAssertEqual(episodes[0].url?.path, "/panel/series/demo/demo/9.mkv")
        XCTAssertThrowsError(try XtreamService.decodeEpisodes(Data("<html>Login</html>".utf8), series: series, connection: connection()))
    }

    func testM3UCategoriesAndConservativeClassification() throws {
        let text = """
        #EXTM3U
        #EXTINF:-1 group-title=" News ",Cinema TV
        https://example.com/channel
        #EXTINF:-1 group-title="news",Second
        https://example.com/live/u/p/1.ts
        #EXTINF:-1 group-title="Cinema",Movie
        https://example.com/movie/u/p/2.mkv
        #EXTINF:-1 tvg-type="live" group-title="Movies",Explicit live
        https://example.com/movie/u/p/3.ts
        #EXTINF:-1,Episode
        https://example.com/series/u/p/4.mp4
        """
        let result = try PlaylistService.parse(Data(text.utf8), baseURL: URL(string: "https://example.com")!)
        XCTAssertEqual(result.channels.map(\.kind), [.live, .live, .movie, .live, .series])
        let categories = CategoryOrganizer.organize(result.channels.filter { $0.kind == .live })
        XCTAssertEqual(categories.map(\.name), [" News ", "news", "Movies"])
        XCTAssertEqual(categories.map(\.count), [1, 1, 1])
    }

    func testConnectionRoundTripKeepsCredentialsInConnectionOnly() throws {
        let connection = try connection()
        let roundTrip = try JSONDecoder().decode(PlaylistConnection.self, from: JSONEncoder().encode(connection))
        XCTAssertEqual(roundTrip, connection)
        XCTAssertEqual(roundTrip.displayName, "example.com")
        // Existing M3U connection has the same natural optional-field representation.
        let playlist = try JSONDecoder().decode(PlaylistConnection.self, from: Data(#"{"url":"https://example.com/list.m3u"}"#.utf8))
        XCTAssertFalse(playlist.isXtream)
    }
}

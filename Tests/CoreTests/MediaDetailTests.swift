import CryptoKit
import Foundation
import SQLite3
import XCTest
@testable import HarborCore

final class MediaDetailTests: XCTestCase {
    func testRatingDisplayUsesOneDecimalWithoutChangingProviderValue() {
        let locale = Locale(identifier: "en_US")
        for (raw, expected) in [("4.85", "4.8"), ("4.859", "4.8"), ("4.89", "4.8"), ("5", "5.0"), ("0.09", "0.0"), ("4,85", "4.8")] {
            let field = MediaMetadata.Field(label: "Rating", value: raw)
            XCTAssertEqual(field.displayValue(locale: locale), expected)
            XCTAssertEqual(field.value, raw)
        }
        XCTAssertEqual(MediaMetadata.Field(label: "Rating", value: "4.85").displayValue(locale: Locale(identifier: "tr_TR")), "4,8")
        for raw in ["4.85 / 5", "85%", "Unknown", "4.8.5"] {
            XCTAssertEqual(MediaMetadata.Field(label: "Rating", value: raw).displayValue(locale: locale), raw)
        }
        XCTAssertEqual(MediaMetadata.Field(label: "Duration", value: "4.85").displayValue(locale: locale), "4.85")
    }

    private let key = Data(repeating: 23, count: 32)
    private var connection: PlaylistConnection {
        PlaylistConnection(url: URL(string: "https://example.com/panel")!, xtream: XtreamLogin(username: "fixture-user", password: "fixture-secret"))
    }
    private func movie(_ id: Int = 0, kind: ContentKind = .movie) -> Channel {
        Channel(id: id, name: "Catalogue title", group: nil, url: URL(string: "https://example.com/Original.MKV?a=%2f&b=2"), kind: kind,
                artworkURL: URL(string: "https://example.com/poster.png"),
                provider: ProviderRecord(id: "0007", container: "MKV", originalURL: "https://example.com/Original.MKV?a=%2f&b=2", order: id,
                                         metadata: Data(#"{"genre":"Catalogue genre","plot":"Catalogue plot"}"#.utf8)))
    }
    private let valid = Data(#"{"info":{"name":"Detail title","plot":"Detail plot","backdrop_path":["https://example.com/wide.png"]},"movie_data":{"stream_id":"0007","container_extension":"avi","direct_source":"https://example.com/different"}}"#.utf8)
    private func location() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("HarborDetail-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root.appendingPathComponent("catalog.sqlite")
    }
    private func sql(_ query: String, url: URL) throws {
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &database), SQLITE_OK)
        defer { sqlite3_close(database) }
        XCTAssertEqual(sqlite3_exec(database, query, nil, nil, nil), SQLITE_OK)
    }

    func testAllowlistedAliasesNestedTypesArtworkOrderAndRedaction() throws {
        let raw = Data(#"{"INFO":{"Title":"Supplied title","Original_Title":"Original","PLOT":"A useful plot","ReleaseDate":2024,"DURATION_SECS":3601,"GENRES":["Drama",null,{"name":"Mystery"}],"CAST":[{"name":"Zeta"},{"name":"Alpha"}],"Director":false,"Rating":8.2,"Country":["UK","TR"],"Language":"English","VIDEO":{"codec_name":"h264","width":1920,"height":1080,"secret":"hidden"},"AUDIO":{"codec_name":"aac","channels":2},"BACKDROP_PATH":[null,"file:///secret","https://example.com/z.png?token=fixture","https://example.com/a.png"],"cover_big":"https://example.com/big.png","password":"fixture-secret","token":"do-not-render"}}"#.utf8)
        let info = MediaMetadata.resolve(channel: movie(), detail: raw, connection: connection)
        XCTAssertEqual(info.title, "Supplied title")
        XCTAssertEqual(info.originalTitle, "Original")
        XCTAssertEqual(info.plot, "A useful plot")
        XCTAssertEqual(info.fields.first { $0.label == "Cast" }?.value, "Zeta, Alpha")
        XCTAssertEqual(info.fields.first { $0.label == "Genre" }?.value, "Drama, Mystery")
        XCTAssertEqual(info.fields.first { $0.label == "Release date" }?.value, "2024")
        XCTAssertNotNil(info.fields.first { $0.label == "Duration" })
        XCTAssertNil(info.fields.first { $0.label == "Director" })
        XCTAssertEqual(info.backdrops.map(\.absoluteString), ["https://example.com/z.png?token=fixture", "https://example.com/a.png"])
        XCTAssertEqual(info.posters.map(\.absoluteString), ["https://example.com/big.png", "https://example.com/poster.png"])
        let visible = ([info.title, info.originalTitle, info.plot].compactMap { $0 } + info.fields.map(\.value)).joined()
        XCTAssertFalse(visible.contains("fixture-secret")); XCTAssertFalse(visible.contains("do-not-render")); XCTAssertFalse(visible.contains("hidden"))
        XCTAssertNil(MediaMetadata.safeText("https://example.com/signed?token=fixture"))
        XCTAssertNil(MediaMetadata.safeText("password=fixture-secret"))
        XCTAssertEqual(MediaMetadata.safeText("Hi fixture-secret", connection: connection), "Hi •••")
        let signed = PlaylistConnection(url: URL(string: "https://example.com/list.m3u?access_token=synthetic-signed-token")!)
        XCTAssertEqual(MediaMetadata.safeText("Value synthetic-signed-token", connection: signed), "Value •••")
        XCTAssertNil(MediaMetadata.safeText("synthetic-signed-token", connection: signed))
    }

    func testMissingMalformedFieldsDoNotInventFactsOrSeasonNumbers() {
        let channel = Channel(id: 0, name: "", group: nil, url: nil, kind: .movie)
        for raw in ["{}", "null", "not json", #"{"info":{"plot":null,"rating":false,"cast":{},"duration":[],"cover":[null]}}"#] {
            let value = MediaMetadata.resolve(channel: channel, detail: Data(raw.utf8))
            XCTAssertNil(value.title); XCTAssertNil(value.plot); XCTAssertTrue(value.fields.isEmpty)
            XCTAssertTrue(value.posters.isEmpty); XCTAssertTrue(value.backdrops.isEmpty)
        }
        let value = MediaMetadata.resolve(channel: channel, detail: Data(#"{"seasons":[{"season_number":0,"name":"Specials"},{"season_number":"010"},{"name":"Unnamed number"},{}]}"#.utf8))
        XCTAssertEqual(value.seasons.map(\.number), ["0", "010", nil])
        XCTAssertEqual(value.seasons.map(\.name), ["Specials", nil, "Unnamed number"])
        XCTAssertEqual(MediaMetadata.resolve(channel: channel, detail: Data(#"{"info":{"name":0}}"#.utf8)).title, "0")
    }

    func testMoviePayloadValidationRejectsEmptyMalformedAndErrorResponses() throws {
        for raw in ["{}", "[]", #"{"error":"Denied"}"#, #"{"info":null}"#, #"{"info":{},"movie_data":{}}"#, #"{"info":{"plot":false,"name":[],"token":"fixture"}}"#] {
            XCTAssertThrowsError(try MediaMetadata.validMoviePayload(Data(raw.utf8)))
        }
        XCTAssertEqual(try MediaMetadata.validMoviePayload(valid), valid)
        XCTAssertNoThrow(try MediaMetadata.validMoviePayload(Data(#"{"data":{"INFO":{"Title":"Valid"}}}"#.utf8)))
    }

    func testDetailRequestUsesNativeReferenceContractAndCannotChangePlayback() throws {
        let channel = movie(), original = channel
        let endpoint = try XtreamURLBuilder.api(connection, action: "get_vod_info", parameters: ["vod_id": channel.provider!.id!])
        let query = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!.queryItems!
        XCTAssertEqual(endpoint.path, "/panel/player_api.php")
        XCTAssertEqual(query.first { $0.name == "vod_id" }?.value, "0007")
        _ = MediaMetadata.resolve(channel: channel, detail: valid)
        XCTAssertEqual(channel, original)
        XCTAssertEqual(channel.url?.absoluteString, "https://example.com/Original.MKV?a=%2f&b=2")
        XCTAssertEqual(channel.provider?.container, "MKV")
    }

    func testSeriesInfoStoredOnceWithOrderedPagedEpisodesAndRawNumbers() async throws {
        let series = Channel(id: 0, name: "Series", group: nil, url: nil, kind: .series, seriesID: "42")
        let payload = #"{"info":{"name":"Provider series","plot":"Top-level plot"},"seasons":[{"season_number":"010","name":"Ten"},{"season_number":"2"}],"episodes":{"2":[{"id":"2","title":"Second","season":"2","episode_num":"005","direct_source":"https://example.com/second.MKV"}],"010":[{"id":"1","title":"First","info":{"duration":"00:45:00","plot":"Episode plot","movie_image":"https://example.com/thumb.jpg"},"episode_num":"003","container_extension":"webm"}]}}"#
        let result = try XtreamService.decodeEpisodeSnapshot(Data(payload.utf8), series: series, connection: connection)
        XCTAssertEqual(result.channels.map(\.name), ["First", "Second"])
        let aliased = payload.replacingOccurrences(of: "\"seasons\":", with: "\"seasons\":null,\"SEASONS\":")
        let aliasResult = try XtreamService.decodeEpisodeSnapshot(Data(aliased.utf8), series: series, connection: connection)
        XCTAssertEqual(aliasResult.channels.map(\.name), ["First", "Second"], "Malformed exact spelling must not hide a usable season-order alias")
        XCTAssertEqual(result.channels.compactMap { $0.provider?.season }, ["010", "2"])
        XCTAssertEqual(result.channels.compactMap { $0.provider?.episode }, ["003", "005"])
        let raw = try XCTUnwrap(result.detailMetadata)
        XCTAssertFalse(String(decoding: raw, as: UTF8.self).contains("episodes"))
        XCTAssertEqual(MediaMetadata.resolve(channel: series, detail: raw).plot, "Top-level plot")
        let url = try location(), store = try CatalogStore(url: url, keyData: key)
        let scope = try await store.scope(for: connection)
        let saved = try await store.saveEpisodes(result, scope: scope, seriesID: "42")
        let reopened = try CatalogStore(url: url, keyData: key)
        let snapshot = try await reopened.snapshot(scope: scope, kind: saved.kind)
        XCTAssertEqual(snapshot?.detailMetadata, raw)
        let page = try await reopened.page(saved, limit: 1)
        XCTAssertEqual(page.channels.first?.provider?.episode, "003")
        let last = try await reopened.page(saved, offset: 1, limit: 1)
        XCTAssertEqual(last.channels.first?.url?.absoluteString, "https://example.com/second.MKV")
    }

    func testEncryptedDetailRestartIsolationFreshnessAndCataloguePreservation() async throws {
        let url = try location(), store = try CatalogStore(url: url, keyData: key)
        let catalogue = try await store.save(PlaylistImport(channels: [movie()], warningCount: 0), connection: connection, kind: .movie)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        _ = try await store.saveMovieDetail(valid, channel: movie(), connection: connection, generation: "g", now: now)
        let reopened = try CatalogStore(url: url, keyData: key)
        let cached = try await reopened.movieDetail(movie(), connection: connection, generation: "g")
        XCTAssertEqual(cached?.metadata, valid)
        XCTAssertTrue(cached!.isFresh(at: now.addingTimeInterval(6 * 3600 - 1)))
        XCTAssertFalse(cached!.isFresh(at: now.addingTimeInterval(6 * 3600)))
        XCTAssertFalse(cached!.isFresh(at: now.addingTimeInterval(-1)))
        let duplicate = try await reopened.movieDetail(movie(1), connection: connection, generation: "g")
        let generation = try await reopened.movieDetail(movie(), connection: connection, generation: "other")
        let kind = try await reopened.movieDetail(movie(kind: .series), connection: connection, generation: "g")
        var other = connection; other.xtream = XtreamLogin(username: "different", password: "fixture-secret")
        let account = try await reopened.movieDetail(movie(), connection: other, generation: "g")
        XCTAssertNil(duplicate); XCTAssertNil(generation); XCTAssertNil(kind); XCTAssertNil(account)
        let page = try await reopened.page(catalogue)
        XCTAssertEqual(page.channels, [movie()])
        XCTAssertNil(try Data(contentsOf: url).range(of: Data("Detail plot".utf8)))
        try await reopened.remove(connection: connection)
        let removed = try await reopened.movieDetail(movie(), connection: connection, generation: "g")
        XCTAssertNil(removed)
    }

    func testInvalidAndInterruptedDetailRefreshKeepLastGoodAndLegacyHeaders() async throws {
        let url = try location(), store = try CatalogStore(url: url, keyData: key)
        let old = try await store.save(PlaylistImport(channels: [movie()], warningCount: 0), connection: connection, kind: .movie)
        XCTAssertNil(old.detailMetadata, "Missing optional detail key remains valid for version-1 headers")
        _ = try await store.saveMovieDetail(valid, channel: movie(), connection: connection, generation: "g")
        do { _ = try await store.saveMovieDetail(Data("{}".utf8), channel: movie(), connection: connection, generation: "g"); XCTFail("Empty replacement") }
        catch PlaylistError.providerResponse {}
        try sql("CREATE TRIGGER fail_detail BEFORE INSERT ON snapshots WHEN NEW.kind LIKE 'detail:%' BEGIN SELECT RAISE(ABORT,'synthetic'); END", url: url)
        do { _ = try await store.saveMovieDetail(valid, channel: movie(), connection: connection, generation: "g"); XCTFail("Interrupted replacement") }
        catch is CatalogStoreError {}
        let cached = try await store.movieDetail(movie(), connection: connection, generation: "g")
        XCTAssertEqual(cached?.metadata, valid)
        let page = try await store.page(old)
        XCTAssertEqual(page.channels, [movie()])
    }

    func testDetailRetentionBoundDoesNotRemoveCatalogueOrEpisodes() async throws {
        let store = try CatalogStore(url: location(), keyData: key)
        let source = try await store.save(PlaylistImport(channels: [movie()], warningCount: 0), connection: connection, kind: .movie)
        let scope = try await store.scope(for: connection)
        let episodes = try await store.saveEpisodes(PlaylistImport(channels: [movie()], warningCount: 0), scope: scope, seriesID: "42")
        for index in 0..<130 {
            _ = try await store.saveMovieDetail(valid, channel: movie(index), connection: connection, generation: "g", now: Date(timeIntervalSince1970: Double(index)))
        }
        let oldest = try await store.movieDetail(movie(1), connection: connection, generation: "g")
        let kept = try await store.movieDetail(movie(2), connection: connection, generation: "g")
        XCTAssertNil(oldest); XCTAssertNotNil(kept)
        let a = try await store.page(source), b = try await store.page(episodes)
        XCTAssertEqual(a.channels, [movie()]); XCTAssertEqual(b.channels, [movie()])
    }

    func testSeriesRefreshWithoutUsefulInfoRetainsMetadataAndRejectsIncompleteReplacement() async throws {
        let store = try CatalogStore(url: location(), keyData: key)
        let scope = try await store.scope(for: connection)
        let old = PlaylistImport(channels: [], warningCount: 0, detailMetadata: valid)
        _ = try await store.saveEpisodes(old, scope: scope, seriesID: "42")
        let incoming = PlaylistImport(channels: [], warningCount: 0, detailMetadata: Data(#"{"info":{"plot":null,"password":"fixture-secret"}}"#.utf8))
        let refreshed = try await store.saveEpisodes(incoming, scope: scope, seriesID: "42")
        XCTAssertEqual(refreshed.detailMetadata, valid)
        let series = Channel(id: 0, name: "Series", group: nil, url: nil, kind: .series, seriesID: "42")
        let repository = LibraryRepository(catalogStore: store, episodeLoader: { _, _ in
            PlaylistImport(channels: [], warningCount: 1, complete: false, detailMetadata: Data(#"{"info":{"name":"Partial"}}"#.utf8))
        })
        do { _ = try await repository.episodeSource(series, connection: connection, refresh: true); XCTFail("Incomplete metadata replaced a valid header") }
        catch PlaylistError.providerResponse {}
        let retained = try await repository.cachedEpisodes(series, connection: connection)
        XCTAssertEqual(retained?.detailMetadata, valid)
    }

    func testArtworkScopeIncludesExactAccountButNotDisplayName() throws {
        let scope = try PlaylistIdentity.artworkScope(for: connection)
        var renamed = connection; renamed.name = "Another display name"
        XCTAssertEqual(try PlaylistIdentity.artworkScope(for: renamed), scope)
        var changed = connection; changed.xtream = XtreamLogin(username: "another", password: "fixture-secret")
        XCTAssertNotEqual(try PlaylistIdentity.artworkScope(for: changed), scope)
        changed = connection; changed.xtream = XtreamLogin(username: "fixture-user", password: "different")
        XCTAssertNotEqual(try PlaylistIdentity.artworkScope(for: changed), scope)
        changed = connection; changed.xtream = XtreamLogin(username: "fixture-user", password: "fixture-secret", output: "MKV")
        XCTAssertNotEqual(try PlaylistIdentity.artworkScope(for: changed), scope)
        XCTAssertNotEqual(try PlaylistIdentity.artworkScope(for: PlaylistConnection(url: connection.url)), scope)
        XCTAssertEqual(scope.count, 64)
    }

    private actor Probe {
        var calls = 0
        var cancellations = 0
        var failure = false
        func fail() { failure = true }
        func load() async throws -> Data {
            calls += 1
            do { try await Task.sleep(for: .milliseconds(150)) }
            catch { cancellations += 1; throw error }
            if failure { throw PlaylistError.network }
            return Data(#"{"info":{"name":"Cached title","plot":"Cached plot"}}"#.utf8)
        }
    }

    func testMovieCoalescingFreshCacheAndFailedRefreshRetention() async throws {
        let store = try CatalogStore(url: location(), keyData: key), probe = Probe()
        let repository = LibraryRepository(catalogStore: store, movieLoader: { _, _ in try await probe.load() })
        async let first = repository.movieDetail(movie(), connection: connection, generation: "g")
        async let second = repository.movieDetail(movie(), connection: connection, generation: "g")
        let (a, b) = try await (first, second)
        XCTAssertEqual(a.metadata, b.metadata)
        _ = try await repository.movieDetail(movie(), connection: connection, generation: "g")
        let calls = await probe.calls
        XCTAssertEqual(calls, 1)
        await probe.fail()
        do { _ = try await repository.movieDetail(movie(), connection: connection, generation: "g", refresh: true); XCTFail("Failure hidden") }
        catch PlaylistError.network {}
        let retained = try await repository.cachedMovieDetail(movie(), connection: connection, generation: "g")
        XCTAssertEqual(retained?.metadata, a.metadata)
    }

    func testFinalMovieWaiterCancellationStopsRequestWithoutPromotion() async throws {
        let store = try CatalogStore(url: location(), keyData: key), probe = Probe()
        let repository = LibraryRepository(catalogStore: store, movieLoader: { _, _ in try await probe.load() })
        let task = Task { try await repository.movieDetail(movie(), connection: connection, generation: "g") }
        for _ in 0..<100 { if await probe.calls > 0 { break }; try await Task.sleep(for: .milliseconds(2)) }
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancelled caller succeeded") } catch {}
        for _ in 0..<100 { if await probe.cancellations > 0 { break }; try await Task.sleep(for: .milliseconds(2)) }
        let cancellations = await probe.cancellations
        XCTAssertEqual(cancellations, 1)
        let cached = try await repository.cachedMovieDetail(movie(), connection: connection, generation: "g")
        XCTAssertNil(cached)
    }

    func testIndependentMovieWaiterCancellationKeepsOtherConsumer() async throws {
        let store = try CatalogStore(url: location(), keyData: key), probe = Probe()
        let repository = LibraryRepository(catalogStore: store, movieLoader: { _, _ in try await probe.load() })
        let first = Task { try await repository.movieDetail(movie(), connection: connection, generation: "g") }
        let second = Task { try await repository.movieDetail(movie(), connection: connection, generation: "g") }
        try await Task.sleep(for: .milliseconds(30)); first.cancel()
        do { _ = try await first.value; XCTFail("Cancelled waiter succeeded") } catch {}
        let result = try await second.value
        XCTAssertTrue(result.isFresh())
        let calls = await probe.calls, cancellations = await probe.cancellations
        XCTAssertEqual(calls, 1); XCTAssertEqual(cancellations, 0)
    }
}

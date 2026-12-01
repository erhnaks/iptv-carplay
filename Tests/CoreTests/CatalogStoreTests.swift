import CryptoKit
import Foundation
import SQLite3
import XCTest
@testable import HarborCore

final class CatalogStoreTests: XCTestCase {
    private let connection = PlaylistConnection(url: URL(string: "https://example.com/get.php?token=private-token&output=MKV")!)
    private let key = Data(repeating: 7, count: 32)

    private func unwrap<T>(_ value: T?) throws -> T { try XCTUnwrap(value) }

    private func location() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("HarborCatalogTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("catalog.sqlite")
    }

    private func item(_ ordinal: Int, kind: ContentKind = .live, name: String? = nil) -> Channel {
        Channel(id: ordinal * 2, name: name ?? "Title \(ordinal)", group: "Źebra 002", url: URL(string: "https://example.com/a/\(ordinal).MKV?token=private-token&x=%2f"),
            kind: kind, categoryID: "z",
            provider: ProviderRecord(id: "009007199254740993", categoryIDs: ["z", "a"], container: "MKV", originalURL: "../source.MKV?token=private-token", order: ordinal,
                season: "010", episode: "002", sourceKey: "raw-key", metadata: Data(#"{"unknown":{"secret":"private-token"},"null":null}"#.utf8)), categoryIDs: ["z", "a", "z"])
    }

    private func execute(_ sql: String, at url: URL) throws {
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
    }

    func testLegacyCachedChannelRetainsProviderDataAfterRemovingAlternatePlaybackURL() async throws {
        let original = item(7)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        // Previous catalogue payloads include an optional, derived alternate URL.
        // Unknown fields must not invalidate the user's saved catalogue.
        legacy["carPlayURL"] = "https://example.com/obsolete-alternate.m3u8"
        let decoded = try JSONDecoder().decode(Channel.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertEqual(decoded, original)
        let url = try location()
        let store = try CatalogStore(url: url, keyData: key)
        _ = try await store.save(PlaylistImport(channels: [decoded], warningCount: 0), connection: connection, kind: .live)
        let reopened = try CatalogStore(url: url, keyData: key)
        let snapshot = try unwrap(try await reopened.snapshot(connection: connection, kind: .live))
        let page = try await reopened.page(snapshot)
        XCTAssertEqual(page.channels, [original])
    }

    func testRoundTripPreservesAllRawFieldsDuplicatesHeadersAndEmptyCategories() async throws {
        let url = try location()
        let store = try CatalogStore(url: url, keyData: key)
        let categories = [LibraryCategory(id: "z", name: "Źebra", count: 0), LibraryCategory(id: "copy", name: "Again", count: 0, contentID: "z"), LibraryCategory(id: "empty", name: "Empty", count: 0)]
        var xtream = connection
        xtream.xtream = XtreamLogin(username: "demo", password: "private-token")
        let channels = [item(7), item(2), item(7)]
        let saved = try await store.save(PlaylistImport(channels: channels, warningCount: 2, categories: categories, headerAttributes: ["x-tvg-url": "https://example.com/epg?token=private-token"]), connection: xtream, kind: .live)
        let reopened = try CatalogStore(url: url, keyData: key)
        let snapshot = try unwrap(try await reopened.snapshot(connection: xtream, kind: .live))
        let page = try await reopened.page(snapshot)
        XCTAssertEqual(page.channels, channels)
        XCTAssertEqual(snapshot.generation, saved.generation)
        XCTAssertEqual(snapshot.categories.map(\.id), categories.map(\.id))
        XCTAssertEqual(snapshot.warningCount, 2)
        XCTAssertEqual(snapshot.headerAttributes["x-tvg-url"], "https://example.com/epg?token=private-token")
        let duplicateCategory = try await reopened.page(snapshot, categoryID: "copy")
        let emptyCategory = try await reopened.page(snapshot, categoryID: "empty")
        XCTAssertEqual(duplicateCategory.channels, channels)
        XCTAssertEqual(emptyCategory.total, 0)
        let bytes = try Data(contentsOf: url)
        XCTAssertNil(bytes.range(of: Data("private-token".utf8)), "Provider URLs and opaque metadata must not be stored as plaintext")
    }

    func testAccountURLModeOutputAndContentKindIsolationButRenameReusesCache() async throws {
        let store = try CatalogStore(url: location(), keyData: key)
        var a = connection
        a.xtream = XtreamLogin(username: "first", password: "one", output: "MKV")
        _ = try await store.save(PlaylistImport(channels: [item(0)], warningCount: 0), connection: a, kind: .live)
        _ = try await store.save(PlaylistImport(channels: [item(4, kind: .movie)], warningCount: 0), connection: a, kind: .movie)
        var renamed = a; renamed.name = "New name"
        let originalScope = try await store.scope(for: a)
        let renameScope = try await store.scope(for: renamed)
        XCTAssertEqual(originalScope, renameScope)
        let movie = try unwrap(try await store.snapshot(connection: renamed, kind: .movie))
        let moviePage = try await store.page(movie)
        XCTAssertEqual(moviePage.channels.map(\.id), [8])
        var variants = [connection]
        var b = a; b.xtream = XtreamLogin(username: "second", password: "one", output: "MKV"); variants.append(b)
        b = a; b.xtream = XtreamLogin(username: "first", password: "two", output: "MKV"); variants.append(b)
        b = a; b.xtream = XtreamLogin(username: "first", password: "one", output: "m3u8"); variants.append(b)
        b = a; b = PlaylistConnection(url: URL(string: "https://other.example.com")!, xtream: b.xtream); variants.append(b)
        for variant in variants {
            let snapshot = try await store.snapshot(connection: variant, kind: .live)
            XCTAssertNil(snapshot)
        }
    }

    func testPartialEmptyAndFailedBulkRefreshRetainCommittedCatalogue() async throws {
        let url = try location(), store = try CatalogStore(url: url, keyData: key)
        let old = try await store.save(PlaylistImport(channels: [item(8)], warningCount: 0), connection: connection, kind: .live)
        for result in [PlaylistImport(channels: [], warningCount: 0), PlaylistImport(channels: [item(1)], warningCount: 1, complete: false)] {
            do { _ = try await store.save(result, connection: connection, kind: .live); XCTFail("Unsafe replacement accepted") }
            catch PlaylistError.providerResponse {} catch { XCTFail("Wrong error") }
        }
        try execute("CREATE TRIGGER fail_batch BEFORE INSERT ON items WHEN NEW.ordinal=3 BEGIN SELECT RAISE(ABORT,'fixture'); END", at: url)
        do { _ = try await store.save(PlaylistImport(channels: (0..<10).map { item($0) }, warningCount: 0), connection: connection, kind: .live); XCTFail("Failed batch accepted") }
        catch is CatalogStoreError {}
        let current = try unwrap(try await store.snapshot(connection: connection, kind: .live))
        let page = try await store.page(current)
        XCTAssertEqual(current.generation, old.generation)
        XCTAssertEqual(page.channels, [item(8)])
    }

    func testM3UAllKindsPromoteAtomicallyAndOldPagesCannotMixGenerations() async throws {
        let url = try location(), store = try CatalogStore(url: url, keyData: key)
        let old = try await store.save(PlaylistImport(channels: [item(0), item(1, kind: .movie)], warningCount: 0), connection: connection, kind: .live)
        try execute("CREATE TRIGGER fail_movie BEFORE INSERT ON items WHEN NEW.title='Fail movie' BEGIN SELECT RAISE(ABORT,'fixture'); END", at: url)
        do { _ = try await store.save(PlaylistImport(channels: [item(3), item(4, kind: .movie, name: "Fail movie")], warningCount: 0), connection: connection, kind: .live); XCTFail("Partial M3U promotion") }
        catch is CatalogStoreError {}
        let retained = try unwrap(try await store.snapshot(connection: connection, kind: .live))
        XCTAssertEqual(retained.generation, old.generation)
        try execute("DROP TRIGGER fail_movie", at: url)
        let new = try await store.save(PlaylistImport(channels: [item(5)], warningCount: 0), connection: connection, kind: .live)
        do { _ = try await store.page(old); XCTFail("Obsolete page accepted") } catch CatalogStoreError.staleSnapshot {}
        let page = try await store.page(new)
        XCTAssertEqual(page.channels, [item(5)])
    }

    func testBoundedPagesUnicodeSearchMembershipAndProviderOrdering() async throws {
        let store = try CatalogStore(url: location(), keyData: key)
        let items = (0..<1257).map { item($0) }
        let snapshot = try await store.save(PlaylistImport(channels: items, warningCount: 0), connection: connection, kind: .live)
        var all: [Channel] = [], offset = 0
        repeat {
            let page = try await store.page(snapshot, categoryID: "z", offset: offset, limit: 100)
            XCTAssertLessThanOrEqual(page.channels.count, 100)
            XCTAssertEqual(page.total, items.count, "Repeated membership must not duplicate records")
            all += page.channels
            guard let next = page.nextOffset else { break }
            offset = next
        } while true
        XCTAssertEqual(all, items)
        let search = try await store.page(snapshot, query: "title 1256")
        XCTAssertEqual(search.channels.map(\.id), [2512])
        let groups = try await store.page(snapshot, query: "zebra 2", limit: 5)
        let expected = items.filter { ($0.group ?? "").localizedStandardContains("zebra 2") }
        XCTAssertEqual(groups.total, expected.count)
        let capped = try await store.page(snapshot, limit: 100_000)
        XCTAssertEqual(capped.channels.count, 500)
    }

    func testDiskBudgetFailureRollsBackInsteadOfEmptyingCache() async throws {
        let store = try CatalogStore(url: location(), keyData: key, maximumBytes: 256 * 1024)
        let old = try await store.save(PlaylistImport(channels: [item(0)], warningCount: 0), connection: connection, kind: .live)
        let large = Channel(id: 8, name: "Large", group: nil, url: item(0).url, provider: ProviderRecord(order: 0, metadata: Data(repeating: 65, count: 512 * 1024)))
        do { _ = try await store.save(PlaylistImport(channels: [large], warningCount: 0), connection: connection, kind: .live); XCTFail("Disk budget ignored") }
        catch CatalogStoreError.capacity {}
        let retained = try unwrap(try await store.snapshot(connection: connection, kind: .live))
        XCTAssertEqual(retained.generation, old.generation)
        let page = try await store.page(retained)
        XCTAssertEqual(page.channels, [item(0)])
    }

    func testCancelledTransactionRetainsPreviousAndLeavesNoStagingRows() async throws {
        let url = try location(), store = try CatalogStore(url: url, keyData: key)
        let old = try await store.save(PlaylistImport(channels: [item(0)], warningCount: 0), connection: connection, kind: .live)
        let large = PlaylistImport(channels: (0..<20_000).map { item($0) }, warningCount: 0)
        let task = Task { try await store.save(large, connection: connection, kind: .live) }
        var sawJournal = false
        for _ in 0..<3000 {
            if FileManager.default.fileExists(atPath: url.path + "-journal") { sawJournal = true; break }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        task.cancel()
        do { _ = try await task.value; XCTFail("Canceled import committed") } catch is CancellationError {}
        XCTAssertTrue(sawJournal, "Cancellation must exercise an active transaction")
        let retained = try unwrap(try await store.snapshot(connection: connection, kind: .live))
        XCTAssertEqual(retained.generation, old.generation)
        let db = try CatalogDatabase(url: url, maximumBytes: 512 * 1024 * 1024)
        XCTAssertEqual(try db.scalar("SELECT count(*) FROM snapshots"), 3, "No abandoned staging generations")
    }

    func testCorruptionWrongKeyAndFutureSchemaNeverSilentlyDropData() async throws {
        let url = try location(), store = try CatalogStore(url: url, keyData: key)
        let snapshot = try await store.save(PlaylistImport(channels: [item(0)], warningCount: 0), connection: connection, kind: .live)
        let other = try CatalogStore(url: url, keyData: Data(repeating: 8, count: 32))
        do { _ = try await other.snapshot(scope: snapshot.scope, kind: "live"); XCTFail("Wrong key accepted") } catch CatalogStoreError.corrupt {}
        try execute("UPDATE items SET payload=x'00'", at: url)
        do { _ = try await store.page(snapshot); XCTFail("Corrupt row silently skipped") } catch CatalogStoreError.corrupt {}
        try execute("PRAGMA user_version=99", at: url)
        do { _ = try CatalogStore(url: url, keyData: key); XCTFail("Future schema overwritten") } catch CatalogStoreError.schema {}
        let db = try CatalogDatabase(url: url, maximumBytes: 512 * 1024 * 1024)
        XCTAssertEqual(try db.scalar("PRAGMA user_version"), 99)
        XCTAssertEqual(try db.scalar("SELECT count(*) FROM items"), 1)
    }

    func testEpisodeCacheScopeOrderExpiryAndFailedReplacement() async throws {
        let store = try CatalogStore(url: location(), keyData: key)
        let scope = try await store.scope(for: connection)
        let channels = [item(7, kind: .series), item(1, kind: .series)]
        let now = Date(timeIntervalSince1970: 10_000)
        let saved = try await store.saveEpisodes(PlaylistImport(channels: channels, warningCount: 0), scope: scope, seriesID: "301", now: now)
        XCTAssertTrue(saved.isFresh(at: now.addingTimeInterval(3599)))
        XCTAssertFalse(saved.isFresh(at: now.addingTimeInterval(3600)))
        XCTAssertFalse(saved.isFresh(at: now.addingTimeInterval(-1)))
        do { _ = try await store.saveEpisodes(PlaylistImport(channels: [item(8)], warningCount: 1, complete: false), scope: scope, seriesID: "301"); XCTFail("Incomplete episodes promoted") }
        catch PlaylistError.providerResponse {}
        let page = try await store.page(saved)
        XCTAssertEqual(page.channels, channels)
        let different = await store.episodeKind(seriesID: "other")
        let missing = try await store.snapshot(scope: scope, kind: different)
        XCTAssertNil(missing)
    }

    func testRemovalOnlyErasesRequestedProviderAndKeepsOtherScope() async throws {
        let store = try CatalogStore(url: location(), keyData: key)
        let other = PlaylistConnection(url: URL(string: "https://example.com/other")!)
        _ = try await store.save(PlaylistImport(channels: [item(0)], warningCount: 0), connection: connection, kind: .live)
        let saved = try await store.save(PlaylistImport(channels: [item(3)], warningCount: 0), connection: other, kind: .live)
        try await store.remove(connection: connection)
        let removed = try await store.snapshot(connection: connection, kind: .live)
        XCTAssertNil(removed)
        let page = try await store.page(saved)
        XCTAssertEqual(page.channels, [item(3)])
    }

    func testCategoryQueryPlanUsesMembershipAndItemPrimaryKeys() async throws {
        let url = try location(), store = try CatalogStore(url: url, keyData: key)
        _ = try await store.save(PlaylistImport(channels: [item(0)], warningCount: 0), connection: connection, kind: .live)
        let db = try CatalogDatabase(url: url, maximumBytes: 512 * 1024 * 1024)
        let plan = try db.statement("EXPLAIN QUERY PLAN SELECT i.ordinal,i.payload FROM memberships m CROSS JOIN items i ON i.generation=m.generation AND i.ordinal=m.ordinal WHERE m.generation='g' AND m.category='z' ORDER BY m.ordinal LIMIT 100 OFFSET 0") { statement in
            var lines: [String] = []
            while try db.step(statement) { lines.append(CatalogDatabase.string(statement, 3)) }
            return lines.joined(separator: "\n")
        }
        XCTAssertTrue(plan.contains("SEARCH m USING PRIMARY KEY"), plan)
        XCTAssertTrue(plan.contains("SEARCH i USING PRIMARY KEY"), plan)
        XCTAssertFalse(plan.contains("SCAN"), plan)
        XCTAssertFalse(plan.contains("TEMP B-TREE"), plan)
    }

    func testExistingResourceIndexUpgradeSupportsBoundedCascadesAndKeepsData() async throws {
        let url = try location(), store = try CatalogStore(url: url, keyData: key)
        let original = item(7)
        let saved = try await store.save(PlaylistImport(channels: [original], warningCount: 0), connection: connection, kind: .live)
        // Simulate the previous schema, including an already-built resource lookup.
        try execute("DROP INDEX resource_lookup_item", at: url)
        let reopened = try CatalogStore(url: url, keyData: key)
        let db = try CatalogDatabase(url: url, maximumBytes: 512 * 1024 * 1024)
        let plan = try db.statement("EXPLAIN QUERY PLAN DELETE FROM items WHERE generation='g' AND ordinal=7") { statement in
            var lines: [String] = []
            while try db.step(statement) { lines.append(CatalogDatabase.string(statement, 3)) }
            return lines.joined(separator: "\n")
        }
        XCTAssertTrue(plan.contains("resource_lookup_item (generation=? AND ordinal=?)"), plan)
        let resolved = try await reopened.resolve([WatchProgressIdentity(original)], snapshot: saved)
        XCTAssertEqual(resolved, [original])
        let replacement = try await reopened.save(PlaylistImport(channels: [item(2)], warningCount: 0), connection: connection, kind: .live)
        let page = try await reopened.page(replacement)
        XCTAssertEqual(page.channels, [item(2)])
        XCTAssertEqual(try db.scalar("SELECT count(*) FROM resource_lookup WHERE generation=?", [.text(saved.generation)]), 0)
        XCTAssertEqual(try db.scalar("PRAGMA user_version"), 1)
        XCTAssertEqual(try db.scalar("SELECT count(*) FROM pragma_foreign_key_check"), 0)
    }

    func testRepeatedPageTotalsStayScopedToQueryCategoryAccountAndGeneration() async throws {
        let store = try CatalogStore(url: location(), keyData: key)
        let rows = (0..<12).map { item($0, name: $0.isMultiple(of: 2) ? "Café \($0)" : "Other \($0)") }
        let snapshot = try await store.save(PlaylistImport(channels: rows, warningCount: 0), connection: connection, kind: .live)
        for offset in stride(from: 0, to: 6, by: 2) {
            let page = try await store.page(snapshot, categoryID: "z", query: " cafe ", offset: offset, limit: 2)
            XCTAssertEqual(page.total, 6)
            XCTAssertEqual(page.channels, Array(rows.filter { $0.name.localizedStandardContains("cafe") }.dropFirst(offset).prefix(2)))
        }
        let empty = try await store.page(snapshot, categoryID: "missing", query: "cafe")
        XCTAssertEqual(empty.total, 0)
        let otherQuery = try await store.page(snapshot, query: "Other")
        XCTAssertEqual(otherQuery.total, 6)
        // Exercise eviction and return to the original query.
        for index in 0..<70 { _ = try await store.page(snapshot, query: "absent-\(index)") }
        let returned = try await store.page(snapshot, categoryID: "z", query: "cafe")
        XCTAssertEqual(returned.total, 6)
        let other = PlaylistConnection(url: URL(string: "https://fixture.invalid/other")!)
        let account = try await store.save(PlaylistImport(channels: [item(9, name: "Café")], warningCount: 0), connection: other, kind: .live)
        let accountPage = try await store.page(account, categoryID: "z", query: "cafe")
        XCTAssertEqual(accountPage.total, 1)
        let replaced = try await store.save(PlaylistImport(channels: [item(3, name: "Other")], warningCount: 0), connection: connection, kind: .live)
        let refreshed = try await store.page(replaced, categoryID: "z", query: "cafe")
        XCTAssertEqual(refreshed.total, 0)
        do { _ = try await store.page(snapshot, categoryID: "z", query: "cafe"); XCTFail("Cached total bypassed generation validation") }
        catch CatalogStoreError.staleSnapshot {}
    }

    func testIndexUpgradeAtDiskBudgetKeepsExistingCacheReadableOffline() async throws {
        let url = try location(), store = try CatalogStore(url: url, keyData: key)
        let original = item(7)
        _ = try await store.save(PlaylistImport(channels: [original], warningCount: 0), connection: connection, kind: .live)
        // Remove the optional index and its free pages to simulate a full old cache.
        try execute("DROP INDEX resource_lookup_item; VACUUM", at: url)
        let bytes = try XCTUnwrap(url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let reopened = try CatalogStore(url: url, keyData: key, maximumBytes: bytes)
        let snapshot = try unwrap(try await reopened.snapshot(connection: connection, kind: .live))
        let page = try await reopened.page(snapshot)
        XCTAssertEqual(page.channels, [original])
        let db = try CatalogDatabase(url: url, maximumBytes: bytes)
        XCTAssertEqual(try db.scalar("SELECT count(*) FROM sqlite_master WHERE name='resource_lookup_item'"), 0)
        XCTAssertEqual(try db.scalar("SELECT count(*) FROM pragma_foreign_key_check"), 0)
    }
    private actor EpisodeProbe {
        var calls = 0
        var cancellations = 0
        var fail = false
        func setFailure() { fail = true }
        func load(_ series: Channel, connection: PlaylistConnection) async throws -> PlaylistImport {
            calls += 1
            do { try await Task.sleep(nanoseconds: 150_000_000) }
            catch { cancellations += 1; throw error }
            if fail { throw PlaylistError.network }
            return PlaylistImport(channels: [Channel(id: 7, name: "Episode", group: series.name, url: URL(string: "https://example.com/e.MKV"), kind: .series)], warningCount: 0)
        }
    }

    func testConcurrentEpisodeRequestsCoalesceAndFreshCacheAvoidsNetwork() async throws {
        let store = try CatalogStore(url: location(), keyData: key)
        let probe = EpisodeProbe()
        let service = LibraryRepository(catalogStore: store, episodeLoader: { try await probe.load($0, connection: $1) })
        let series = Channel(id: 0, name: "Series", group: nil, url: nil, kind: .series, seriesID: "301")
        async let first = service.episodeSource(series, connection: connection)
        async let second = service.episodeSource(series, connection: connection)
        let (a, b) = try await (first, second)
        XCTAssertEqual(a.count, 1); XCTAssertEqual(b.count, 1)
        let cached = try await service.episodeSource(series, connection: connection)
        XCTAssertEqual(cached.count, 1)
        let calls = await probe.calls
        XCTAssertEqual(calls, 1)
        await probe.setFailure()
        do { _ = try await service.episodeSource(series, connection: connection, refresh: true); XCTFail("Failed refresh should report its error") }
        catch PlaylistError.network {}
        let retained = try await service.cachedEpisodes(series, connection: connection)
        XCTAssertEqual(retained?.count, 1)
    }

    func testCancelOnlyEpisodeWaiterCancelsObsoleteNetworkRequest() async throws {
        let store = try CatalogStore(url: location(), keyData: key)
        let probe = EpisodeProbe()
        let service = LibraryRepository(catalogStore: store, episodeLoader: { try await probe.load($0, connection: $1) })
        let series = Channel(id: 0, name: "Series", group: nil, url: nil, kind: .series, seriesID: "301")
        let task = Task { try await service.episodeSource(series, connection: connection) }
        for _ in 0..<100 {
            if await probe.calls > 0 { break }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancellation ignored") } catch is CancellationError {}
        let cancellations = await probe.cancellations
        XCTAssertEqual(cancellations, 1)
        let cached = try await service.cachedEpisodes(series, connection: connection)
        XCTAssertNil(cached)
    }

    func testOneCancelledEpisodeWaiterDoesNotCancelAnotherConsumer() async throws {
        let store = try CatalogStore(url: location(), keyData: key)
        let probe = EpisodeProbe()
        let service = LibraryRepository(catalogStore: store, episodeLoader: { try await probe.load($0, connection: $1) })
        let series = Channel(id: 0, name: "Series", group: nil, url: nil, kind: .series, seriesID: "301")
        let first = Task { try await service.episodeSource(series, connection: connection) }
        let second = Task { try await service.episodeSource(series, connection: connection) }
        try await Task.sleep(nanoseconds: 40_000_000)
        first.cancel()
        do { _ = try await first.value; XCTFail("Cancelled waiter returned content") } catch is CancellationError {}
        let result = try await second.value
        XCTAssertEqual(result.count, 1)
        let calls = await probe.calls, cancellations = await probe.cancellations
        XCTAssertEqual(calls, 1); XCTAssertEqual(cancellations, 0)
    }

    func testCacheRetentionAndFreshnessPolicies() async throws {
        let store = try CatalogStore(url: location(), keyData: key)
        let now = Date(timeIntervalSince1970: 20_000)
        for index in 0..<4 {
            let account = PlaylistConnection(url: URL(string: "https://example.com/account/\(index)")!)
            _ = try await store.save(PlaylistImport(channels: [item(index)], warningCount: 0), connection: account, kind: .live, now: now.addingTimeInterval(Double(index)))
        }
        let expired = try await store.snapshot(connection: PlaylistConnection(url: URL(string: "https://example.com/account/0")!), kind: .live)
        XCTAssertNil(expired)
        let current = PlaylistConnection(url: URL(string: "https://example.com/account/3")!)
        let live = try unwrap(try await store.snapshot(connection: current, kind: .live))
        XCTAssertTrue(live.isFresh(at: live.savedAt.addingTimeInterval(899)))
        XCTAssertFalse(live.isFresh(at: live.savedAt.addingTimeInterval(900)))
        let scope = try await store.scope(for: current)
        for index in 0..<129 {
            _ = try await store.saveEpisodes(PlaylistImport(channels: [item(0)], warningCount: 0), scope: scope, seriesID: "\(index)", now: now.addingTimeInterval(Double(index)))
        }
        let oldKind = await store.episodeKind(seriesID: "0")
        let old = try await store.snapshot(scope: scope, kind: oldKind)
        XCTAssertNil(old)
        let retainedLive = try await store.snapshot(connection: current, kind: .live)
        XCTAssertNotNil(retainedLive)
    }

    func testUnavailableCacheKeepsValidNetworkContentUsableAndReportsNoPersistence() async throws {
        let url = try location(), store = try CatalogStore(url: url, keyData: key)
        let old = try await store.save(PlaylistImport(channels: [item(0)], warningCount: 0), connection: connection, kind: .live)
        try execute("CREATE TRIGGER fail_cache BEFORE INSERT ON items BEGIN SELECT RAISE(ABORT,'fixture'); END", at: url)
        let repository = LibraryRepository(catalogStore: store)
        let result = try await repository.save(PlaylistImport(channels: [item(7)], warningCount: 0), connection: connection, kind: .live, savingConnection: false, replacingSavedConnection: false)
        XCTAssertFalse(result.persisted)
        let page = try await repository.page(result.source)
        XCTAssertEqual(page.channels, [item(7)])
        let retained = try unwrap(try await store.snapshot(connection: connection, kind: .live))
        XCTAssertEqual(retained.generation, old.generation)
    }

    func testRemovingCacheCancelsEpisodeRequestAndCannotRecreateRemovedScope() async throws {
        let store = try CatalogStore(url: location(), keyData: key)
        let probe = EpisodeProbe()
        let repository = LibraryRepository(catalogStore: store, episodeLoader: { try await probe.load($0, connection: $1) })
        let series = Channel(id: 0, name: "Series", group: nil, url: nil, kind: .series, seriesID: "301")
        let task = Task { try await repository.episodeSource(series, connection: connection) }
        for _ in 0..<100 {
            if await probe.calls > 0 { break }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        try await repository.removeCached(connection)
        do { _ = try await task.value; XCTFail("Removed request still completed") } catch is CancellationError {}
        let cached = try await repository.cachedEpisodes(series, connection: connection)
        XCTAssertNil(cached)
    }

    func testCorruptCachedEpisodePageRetriesProviderInsteadOfReturningBrokenCache() async throws {
        let url = try location(), store = try CatalogStore(url: url, keyData: key)
        let probe = EpisodeProbe()
        let repository = LibraryRepository(catalogStore: store, episodeLoader: { try await probe.load($0, connection: $1) })
        let series = Channel(id: 0, name: "Series", group: nil, url: nil, kind: .series, seriesID: "301")
        _ = try await repository.episodeSource(series, connection: connection)
        try execute("UPDATE items SET payload=x'00'", at: url)
        let recovered = try await repository.episodeSource(series, connection: connection)
        let page = try await repository.page(recovered)
        XCTAssertEqual(page.channels.first?.name, "Episode")
        let calls = await probe.calls
        XCTAssertEqual(calls, 2)
    }

    func testMissingStoredRowsReportCorruptionInsteadOfAnEndlessNextPage() async throws {
        let url = try location(), store = try CatalogStore(url: url, keyData: key)
        let saved = try await store.save(PlaylistImport(channels: [item(0), item(1)], warningCount: 0), connection: connection, kind: .live)
        try execute("PRAGMA foreign_keys=ON; DELETE FROM items WHERE ordinal=1", at: url)
        do { _ = try await store.page(saved); XCTFail("Missing cached rows silently accepted") } catch CatalogStoreError.corrupt {}
    }

    func testCandidateImportCannotEvictStillSavedConnectionBeforeKeychainPromotion() async throws {
        let store = try CatalogStore(url: location(), keyData: key)
        let saved = PlaylistConnection(url: URL(string: "https://example.com/saved")!)
        let initial = try await store.save(PlaylistImport(channels: [item(0)], warningCount: 0), connection: saved, kind: .live, now: Date(timeIntervalSince1970: 100))
        for index in 1...2 {
            let inactive = PlaylistConnection(url: URL(string: "https://example.com/inactive/\(index)")!)
            _ = try await store.save(PlaylistImport(channels: [item(index)], warningCount: 0), connection: inactive, kind: .live, now: Date(timeIntervalSince1970: Double(100 + index)))
        }
        _ = try await store.save(PlaylistImport(channels: [item(7)], warningCount: 0), connection: connection, kind: .live, savingConnection: true, replacingSavedConnection: true, preservingConnection: saved)
        // No Keychain promotion follows: model cancellation or a Keychain write failure keeps this connection authoritative.
        let retained = try unwrap(try await store.snapshot(connection: saved, kind: .live))
        XCTAssertEqual(retained.generation, initial.generation)
        let page = try await store.page(retained)
        XCTAssertEqual(page.channels, [item(0)])
    }

}

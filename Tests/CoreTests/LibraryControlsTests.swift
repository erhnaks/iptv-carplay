import Foundation
import CryptoKit
import SQLite3
import XCTest
@testable import HarborCore

final class LibraryControlsTests: XCTestCase {
    private let key=Data(repeating:17,count:32)
    private let account=PlaylistConnection(url:URL(string:"https://example.invalid/list?token=synthetic-secret")!)
    private func location() throws -> URL {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("LibraryControls-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        addTeardownBlock { try? FileManager.default.removeItem(at:folder) }
        return folder.appendingPathComponent("state.sqlite")
    }
    private func item(_ n: Int, kind: ContentKind = .movie, source: String? = nil, series: String? = nil) -> Channel {
        Channel(id:n,name:"Provider title \(n)",group:nil,url:URL(string:source ?? "https://example.invalid/\(n).MKV?token=synthetic-secret"),kind:kind,seriesID:series,
                provider:ProviderRecord(id:String(n),container:"MKV",originalURL:source,order:n))
    }
    private func request(_ c: Channel, parent: Channel? = nil) -> WatchProgressRequest {
        WatchProgressRequest(channel:c,connection:account,series:parent)
    }
    private func progress(_ r: WatchProgressRequest) throws -> WatchProgress {
        try XCTUnwrap(WatchProgress.recording(position:42,duration:100,request:r))
    }
    func testFavouriteRestartAppendIdempotenceOrderingAndIsolation() async throws {
        let url=try location(), store=WatchProgressStore(url:url,keyData:key)
        for n in [7,2,10] { try await store.setFavourite(true,channel:item(n),connection:account) }
        try await store.setFavourite(true,channel:item(7),connection:account)
        let first=try await store.favourites(connection:account,kind:.movie)
        XCTAssertEqual(first.map(\.channel.id),[7,2,10])
        try await store.moveFavourite(connection:account,kind:.movie,item:first[2].id,before:first[0].id)
        let reopened=WatchProgressStore(url:url,keyData:key)
        var renamed=account; renamed.name="New name"
        let values=try await reopened.favourites(connection:renamed,kind:.movie)
        XCTAssertEqual(values.map(\.channel.id),[10,7,2])
        let emptyKind=try await reopened.favourites(connection:account,kind:.live)
        let other=PlaylistConnection(url:URL(string:"https://example.invalid/other")!)
        let emptyAccount=try await reopened.favourites(connection:other,kind:.movie)
        XCTAssertTrue(emptyKind.isEmpty); XCTAssertTrue(emptyAccount.isEmpty)
        let bytes=try Data(contentsOf:url)
        XCTAssertNil(bytes.range(of:Data("synthetic-secret".utf8)))
        XCTAssertNil(bytes.range(of:Data("Provider title".utf8)))
    }
    func testPagingRemovalAndBatchedFlags() async throws {
        let store=WatchProgressStore(url:try location(),keyData:key)
        for n in 0..<205 { try await store.setFavourite(true,channel:item(n),connection:account) }
        let middle=try await store.favourites(connection:account,kind:.movie,offset:100,limit:101)
        XCTAssertEqual(middle.count,101); XCTAssertEqual(middle.first?.channel.id,100)
        try await store.setFavourite(false,channel:item(100),connection:account)
        let flags=try await store.favouriteFlags([request(item(0)),request(item(100)),request(item(204))])
        XCTAssertEqual(flags,[true,false,true])
    }
    func testDeletingLatestEpisodeRepairsPointerRejectsQueuedWritesAndKeepsOtherData() async throws {
        let store=WatchProgressStore(url:try location(),keyData:key)
        let parent=item(900,kind:.series,series:"900")
        let a=request(item(1,kind:.series),parent:parent), b=request(item(2,kind:.series),parent:parent)
        let ta=try await store.historyTicket(a), tb=try await store.historyTicket(b)
        try await store.save(progress(a),for:a,ticket:ta)
        try await store.save(progress(b),for:b,ticket:tb)
        try await store.setFavourite(true,channel:parent,connection:account)
        try await store.removeHistory(request(parent),connection:account)
        let rejected=try await store.save(progress(b),for:b,ticket:tb)
        XCTAssertFalse(rejected)
        let values=try await store.load([a,b,request(parent)])
        XCTAssertNotNil(values[0]); XCTAssertNil(values[1]); XCTAssertNil(values[2])
        let stillFavourite=try await store.isFavourite(parent,connection:account)
        XCTAssertTrue(stillFavourite)
        let fresh=try await store.beginHistory(b)
        let accepted=try await store.save(progress(b),for:b,ticket:fresh.1)
        XCTAssertTrue(accepted)
    }
    func testAccountClearSuppressesOldSessionButPreservesFavouritesAndOtherAccount() async throws {
        let store=WatchProgressStore(url:try location(),keyData:key), r=request(item(3))
        let ticket=try await store.historyTicket(r)
        try await store.save(progress(r),for:r,ticket:ticket)
        let other=PlaylistConnection(url:URL(string:"https://other.invalid/list")!)
        let otherR=WatchProgressRequest(channel:item(3),connection:other)
        try await store.save(progress(otherR),for:otherR)
        try await store.setFavourite(true,channel:item(3),connection:account)
        try await store.removeHistory(nil,connection:account)
        let accepted=try await store.save(progress(r),for:r,ticket:ticket)
        XCTAssertFalse(accepted)
        let values=try await store.load([r,otherR])
        XCTAssertNil(values[0]); XCTAssertNotNil(values[1])
        let fav=try await store.isFavourite(item(3),connection:account)
        XCTAssertTrue(fav)
    }
    func testUpgradeFromV1PreservesProgressAndWrongKeyDoesNotMigrate() async throws {
        let url=try location(), store=WatchProgressStore(url:url,keyData:key), r=request(item(8))
        try await store.save(progress(r),for:r)
        let db=try CatalogDatabase(url:url,maximumBytes:128*1024*1024)
        try db.execute("DROP TABLE recents"); try db.execute("DROP TABLE favourites"); try db.execute("DROP TABLE history_epoch"); try db.execute("DROP INDEX series_target"); try db.execute("PRAGMA user_version=1")
        let bytes=try Data(contentsOf:url)
        let wrong=WatchProgressStore(url:url,keyData:Data(repeating:0,count:32))
        do { _=try await wrong.load([r]); XCTFail("Wrong key accepted") } catch {}
        XCTAssertEqual(try Data(contentsOf:url),bytes)
        let migrated=WatchProgressStore(url:url,keyData:key)
        let saved=try await migrated.load([r])
        XCTAssertEqual(saved[0]?.position,42)
        try await migrated.setFavourite(true,channel:item(8),connection:account)
        XCTAssertEqual(try db.scalar("PRAGMA user_version"),3)
    }
    func testFailedDeleteAndReorderRollback() async throws {
        let url=try location(), store=WatchProgressStore(url:url,keyData:key), r=request(item(0))
        try await store.save(progress(r),for:r)
        for n in 0..<3 { try await store.setFavourite(true,channel:item(n),connection:account) }
        let rows=try await store.favourites(connection:account,kind:.movie)
        let db=try CatalogDatabase(url:url,maximumBytes:128*1024*1024)
        try db.execute("CREATE TRIGGER fail_delete BEFORE DELETE ON progress BEGIN SELECT RAISE(ABORT,'synthetic'); END")
        do { try await store.removeHistory(r,connection:account); XCTFail("Expected failure") } catch {}
        let retained=try await store.load([r]); XCTAssertNotNil(retained[0])
        try db.execute("CREATE TRIGGER fail_rank BEFORE UPDATE ON favourites WHEN NEW.rank=0 BEGIN SELECT RAISE(ABORT,'synthetic'); END")
        do { try await store.moveFavourite(connection:account,kind:.movie,item:rows[2].id,before:rows[0].id); XCTFail("Expected failure") } catch {}
        let order=try await store.favourites(connection:account,kind:.movie)
        XCTAssertEqual(order.map(\.id),rows.map(\.id))
    }
    func testUnavailableFavouriteSurvivesProviderRemoval() async throws {
        let state=WatchProgressStore(url:try location(),keyData:key)
        let catalog=try CatalogStore(url:location(),keyData:key)
        let original=item(7)
        try await state.setFavourite(true,channel:original,connection:account)
        _=try await catalog.save(PlaylistImport(channels:[original,item(2)],warningCount:0),connection:account,kind:.movie)
        let replacement=try await catalog.save(PlaylistImport(channels:[item(2)],warningCount:0),connection:account,kind:.movie)
        let bookmarks=try await state.favourites(connection:account,kind:.movie)
        let current=try await catalog.resolve(bookmarks.map { WatchProgressIdentity($0.channel) },snapshot:replacement)
        XCTAssertEqual(bookmarks.count,1); XCTAssertNil(current[0])
        XCTAssertEqual(bookmarks[0].channel.url,original.url,"User bookmark retained; resolver never returns its stale URL")
    }

    func testCurrentCatalogueResolutionDuplicatesRefreshAndLegacyIndexBackfill() async throws {
        let url=try location(), catalog=try CatalogStore(url:url,keyData:key)
        let a=item(1,source:"https://example.invalid/a"), b=item(1,source:"https://example.invalid/b")
        let snapshot=try await catalog.save(PlaylistImport(channels:[a,b,item(2)],warningCount:0),connection:account,kind:.movie)
        let db=try CatalogDatabase(url:url,maximumBytes:512*1024*1024)
        try db.execute("DELETE FROM resource_indexed"); try db.execute("DELETE FROM resource_lookup")
        try db.execute("CREATE TRIGGER fail_backfill BEFORE INSERT ON resource_lookup WHEN NEW.ordinal=1 BEGIN SELECT RAISE(ABORT,'synthetic'); END")
        do {
            _=try await catalog.resolve([WatchProgressIdentity(a)],snapshot:snapshot)
            XCTFail("Expected interrupted backfill")
        } catch {}
        XCTAssertEqual(try db.scalar("SELECT count(*) FROM resource_lookup"),0)
        XCTAssertEqual(try db.scalar("SELECT count(*) FROM resource_indexed"),0)
        XCTAssertEqual(try db.scalar("SELECT count(*) FROM items"),3)
        try db.execute("DROP TRIGGER fail_backfill")
        let resolved=try await catalog.resolve([WatchProgressIdentity(b),WatchProgressIdentity(a),WatchProgressIdentity(item(99))],snapshot:snapshot)
        XCTAssertEqual(resolved[0]?.url,b.url); XCTAssertEqual(resolved[1]?.provider?.originalURL,a.provider?.originalURL)
        XCTAssertNil(resolved[2])
        _=try await catalog.save(PlaylistImport(channels:[b],warningCount:0),connection:account,kind:.movie)
        do { _=try await catalog.resolve([WatchProgressIdentity(a)],snapshot:snapshot); XCTFail("Stale generation accepted") } catch CatalogStoreError.staleSnapshot {}
    }
}

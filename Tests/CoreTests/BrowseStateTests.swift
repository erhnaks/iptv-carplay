import Foundation
import XCTest
@testable import HarborCore

final class BrowseStateTests: XCTestCase {
    private let connection = PlaylistConnection(url: URL(string: "https://fixture.invalid/list?token=private-token")!)
    private let key = Data(repeating: 9, count: 32)
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("HarborBrowse-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testEncryptedStateSurvivesNewStoreAndRename() async throws {
        let url = try folder()
        let store = try BrowseStateStore(directory: url, keyData: key)
        let expected = BrowseState(categoryID: "z:private-token", query: "Private title", generation: "generation", anchorID: 15, pageOffset: 100)
        try await store.save(expected, connection: connection, kind: .live, sequence: 1)
        let reopened = try BrowseStateStore(directory: url, keyData: key)
        var renamed = connection; renamed.name = "Renamed"
        let restored = try await reopened.load(connection: renamed, kind: .live)
        XCTAssertEqual(restored, expected)
        for file in try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
            XCTAssertFalse(file.lastPathComponent.contains("private-token"))
            let bytes = try Data(contentsOf: file)
            XCTAssertNil(bytes.range(of: Data("private-token".utf8)))
            XCTAssertNil(bytes.range(of: Data("Private title".utf8)))
        }
    }

    func testStateIsIsolatedByURLCredentialsModeOutputAndKind() async throws {
        let store = try BrowseStateStore(directory: folder(), keyData: key)
        var a = connection; a.xtream = XtreamLogin(username: "one", password: "pass", output: "MKV")
        let state = BrowseState(categoryID: "sports", generation: "old", anchorID: 8)
        try await store.save(state, connection: a, kind: .live, sequence: 1)
        let movie = try await store.load(connection: a, kind: .movie)
        XCTAssertEqual(movie, BrowseState())
        var variants = [connection, PlaylistConnection(url: URL(string: "https://other.invalid")!, xtream: a.xtream)]
        var b = a; b.xtream = XtreamLogin(username: "two", password: "pass", output: "MKV"); variants.append(b)
        b = a; b.xtream = XtreamLogin(username: "one", password: "other", output: "MKV"); variants.append(b)
        b = a; b.xtream = XtreamLogin(username: "one", password: "pass", output: "m3u8"); variants.append(b)
        for variant in variants {
            let result = try await store.load(connection: variant, kind: .live)
            XCTAssertEqual(result, BrowseState())
        }
    }

    func testDelayedWritesCannotOverwriteNewerSelectionOrReviveRemovedState() async throws {
        let store = try BrowseStateStore(directory: folder(), keyData: key)
        let current = BrowseState(categoryID: "new")
        try await store.save(current, connection: connection, kind: .live, sequence: 10)
        try await store.save(BrowseState(categoryID: "old"), connection: connection, kind: .live, sequence: 9)
        let kept = try await store.load(connection: connection, kind: .live)
        XCTAssertEqual(kept, current)
        try await store.remove(connection: connection, sequence: 11)
        try await store.save(current, connection: connection, kind: .live, sequence: 10)
        let removed = try await store.load(connection: connection, kind: .live)
        XCTAssertEqual(removed, BrowseState())
        try await store.save(current, connection: connection, kind: .live, sequence: 12)
        let reimported = try await store.load(connection: connection, kind: .live)
        XCTAssertEqual(reimported, current)
        try await store.remove(connection: connection, sequence: 11)
        let retainedNewer = try await store.load(connection: connection, kind: .live)
        XCTAssertEqual(retainedNewer, current)
    }

    func testRefreshKeepsValidCategoryButDropsPositionalAnchorAndMissingCategory() {
        let categories = [LibraryCategory(id: "z", name: "Zebra", count: 0)]
        let state = BrowseState(categoryID: "z", query: "Keep query", generation: "one", anchorID: 200, pageOffset: 123)
        let same = state.reconciled(categories: categories, generation: "one")
        XCTAssertEqual(same.anchorID, 200); XCTAssertEqual(same.pageOffset, 100)
        let refreshed = state.reconciled(categories: categories, generation: "two")
        XCTAssertEqual(refreshed.categoryID, "z"); XCTAssertEqual(refreshed.query, "Keep query")
        XCTAssertNil(refreshed.anchorID); XCTAssertEqual(refreshed.pageOffset, 0)
        let removed = state.reconciled(categories: [], generation: "one")
        XCTAssertNil(removed.categoryID); XCTAssertNil(removed.anchorID); XCTAssertEqual(removed.pageOffset, 0)
    }

    func testCorruptPreferencesNeverAppearAsValidState() async throws {
        let url = try folder(), store = try BrowseStateStore(directory: url, keyData: key)
        try await store.save(BrowseState(categoryID: "z"), connection: connection, kind: .live, sequence: 1)
        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil).first)
        try Data([1,2,3]).write(to: file)
        do { _ = try await store.load(connection: connection, kind: .live); XCTFail("Corrupt preferences accepted") } catch {}
    }

    func testCategorySearchKeepsWireOrderEmptyCategoriesDuplicatesAndUnicode() throws {
        let categories = [LibraryCategory(id: "z", name: "Źebra 10", count: 0), LibraryCategory(id: "a", name: "Zebra 2", count: 4),
                          LibraryCategory(id: "duplicate", name: "Źebra 10", count: 0), LibraryCategory(id: "empty", name: nil, count: 0)]
        XCTAssertEqual(try CategorySearch.matching(categories, query: " zebra ", unnamedTitle: "Uncategorized").map(\.id), ["z","a","duplicate"])
        XCTAssertEqual(try CategorySearch.matching(categories, query: "Uncategorized", unnamedTitle: "Uncategorized").map(\.id), ["empty"])
        XCTAssertEqual(try CategorySearch.matching(categories, query: "   ", unnamedTitle: "Uncategorized"), categories)
    }

    func testTenThousandCategoriesStaySearchableInProviderOrder() throws {
        let categories = (0..<10_000).map { LibraryCategory(id: "\($0)", name: "Category \(10_000 - $0)", count: 0) }
        let results = try CategorySearch.matching(categories, query: "Category 1", unnamedTitle: "Uncategorized")
        XCTAssertEqual(results.first?.id, "0")
        XCTAssertEqual(results.last?.id, "9999")
        XCTAssertEqual(categories.first?.id, "0")
    }

    func testCancelledSearchDoesNotReturnObsoleteResults() async throws {
        let task = Task {
            while !Task.isCancelled { await Task.yield() }
            return try CategorySearch.matching([], query: "", unnamedTitle: "Uncategorized")
        }
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancelled search completed") } catch is CancellationError {}
    }
    func testDeepBookmarkPageDoesNotDecodeThePrecedingCatalogue() async throws {
        let root = try folder()
        let store = try CatalogStore(url: root.appendingPathComponent("catalog.sqlite"), keyData: key)
        let items = (0..<2000).map { Channel(id: $0, name: "Title \($0)", group: nil, url: URL(string: "https://fixture.invalid/\($0).MKV")) }
        let snapshot = try await store.save(PlaylistImport(channels: items, warningCount: 0), connection: connection, kind: .live)
        let state = BrowseState(generation: snapshot.generation, anchorID: 1325, pageOffset: 1300)
        let db = try CatalogDatabase(url: root.appendingPathComponent("catalog.sqlite"), maximumBytes: 512 * 1024 * 1024)
        // A prefix hydration would fail authentication. An indexed page need not decode it.
        try db.execute("UPDATE items SET payload=x'00' WHERE generation=? AND ordinal<?", [.text(snapshot.generation), .integer(1300)])
        let page = try await store.page(snapshot, offset: state.pageOffset)
        XCTAssertEqual(page.channels.map(\.id), Array(1300..<1400))
        XCTAssertEqual(page.total, 2000)
        XCTAssertEqual(page.nextOffset, 1400)
    }

}

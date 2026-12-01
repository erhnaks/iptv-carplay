import Foundation
import XCTest
@testable import HarborCore

final class LibraryShelfTests: XCTestCase {
    private func categories() -> [LibraryCategory] {
        [LibraryCategory(id: "z", name: "Zeta", count: 130),
         LibraryCategory(id: "a", name: "Alpha", count: 1),
         LibraryCategory(id: "empty", name: "Empty", count: 0),
         LibraryCategory(id: "duplicate", name: "Zeta again", count: 130, contentID: "z"),
         LibraryCategory(id: "later", name: "Later", count: 1)]
    }
    private func items() -> [Channel] {
        (0..<132).map { index in
            let category = index < 130 ? "z" : (index == 130 ? "a" : "later")
            return Channel(id: 500 - index, name: "Title \(500 - index)", group: category,
                url: URL(string: "https://fixture.invalid/original/\(index).MKV?x=%2f"), kind: .movie,
                categoryID: category, provider: ProviderRecord(id: "same-provider-ID", categoryIDs: [category],
                    container: "MKV", originalURL: "https://fixture.invalid/original/\(index).MKV?x=%2f", order: index))
        }
    }

    func testPreviewsKeepOrderDuplicatesEmptyCategoriesAndTwentyItemLimit() async throws {
        let rows = items()
        let source = LibrarySource.memory(try LibrarySection(channels: rows, categories: categories()))
        let repository = LibraryRepository()
        let page = try await repository.shelfPreview(source, category: categories()[0])
        XCTAssertEqual(page.channels, Array(rows.prefix(20)))
        XCTAssertEqual(page.count, 130)
        let duplicate = try await repository.shelfPreview(source, category: categories()[3])
        XCTAssertEqual(page.channels, duplicate.channels)
        let empty = try await repository.shelfPreview(source, category: categories()[2])
        XCTAssertEqual(empty.count, 0)
        XCTAssertTrue(empty.channels.isEmpty)
        let later = try await repository.shelfPreview(source, category: categories()[4])
        XCTAssertEqual(later.channels, [rows[131]])
        XCTAssertEqual(source.categories.map(\.id), ["z", "a", "empty", "duplicate", "later"])
        let full = try await repository.page(source, categoryID: "z")
        let remainder = try await repository.page(source, categoryID: "z", offset: try XCTUnwrap(full.nextOffset))
        XCTAssertEqual(full.channels + remainder.channels, Array(rows.prefix(130)))
    }

    func testStoredPreviewsDoNotDecodeUnrequestedRowsOrCategories() async throws {
        let folder = URL.temporaryDirectory.appendingPathComponent("HarborShelfTests-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("catalog.sqlite")
        let store = try CatalogStore(url: url, keyData: Data(repeating: 5, count: 32))
        let account = PlaylistConnection(url: URL(string: "https://fixture.invalid")!, xtream: XtreamLogin(username: "demo", password: "demo"))
        let snapshot = try await store.save(PlaylistImport(channels: items(), warningCount: 0, categories: categories()), connection: account, kind: .movie)
        let db = try CatalogDatabase(url: url, maximumBytes: 512 * 1024 * 1024)
        // The requested shelf needs only ordinals 0...19, never 20...129 or the later category.
        try db.execute("UPDATE items SET payload=x'00' WHERE (ordinal>=20 AND ordinal<130) OR ordinal=131")
        let repository = LibraryRepository(catalogStore: store)
        let page = try await repository.shelfPreview(.stored(snapshot), category: categories()[0])
        XCTAssertEqual(page.channels.count, 20)
        let duplicate = try await repository.shelfPreview(.stored(snapshot), category: categories()[3])
        XCTAssertEqual(duplicate.channels, page.channels)
        do { _ = try await repository.shelfPreview(.stored(snapshot), category: categories()[4]); XCTFail("Requested corrupt rows must report failure") }
        catch is CatalogStoreError {}
    }

    func testCategorylessContentAndCancelledPreviewRemainSafe() async throws {
        let source = LibrarySource.memory(try LibrarySection(channels: items(), categories: []))
        let repository = LibraryRepository()
        let page = try await repository.shelfPreview(source, category: nil)
        XCTAssertNil(page.categoryID)
        XCTAssertEqual(page.channels.count, 20)
        XCTAssertEqual(page.count, 132)
        let empty = try await repository.shelfPreview(.memory(try LibrarySection(channels: [], categories: [])), category: nil)
        XCTAssertTrue(empty.channels.isEmpty)
        let work = Task {
            while !Task.isCancelled { await Task.yield() }
            return try await repository.shelfPreview(source, category: nil)
        }
        work.cancel()
        do { _ = try await work.value; XCTFail("Obsolete preview completed") } catch is CancellationError {}
    }

    func testLegacyBrowsePreferencesDecodeAndShelfIdentityReconciles() throws {
        let legacy = try JSONDecoder().decode(BrowseState.self, from: Data(#"{"query":"old query","pageOffset":0}"#.utf8))
        XCTAssertNil(legacy.shelfID)
        XCTAssertNil(legacy.posterGrid)
        let state = BrowseState(generation: "old", shelfID: "z")
        XCTAssertEqual(state.reconciled(categories: categories(), generation: "new").shelfID, "z")
        XCTAssertNil(state.reconciled(categories: [], generation: "new").shelfID)
        let grid = PosterGridBookmark(categoryID: "z", query: "Title", generation: "old", anchorID: 320, pageOffset: 100)
        let selected = BrowseState(generation: "old", posterGrid: grid)
        XCTAssertEqual(try JSONDecoder().decode(BrowseState.self, from: JSONEncoder().encode(selected)), selected)
        XCTAssertEqual(selected.reconciled(categories: categories(), generation: "old").posterGrid, grid)
        XCTAssertNil(selected.reconciled(categories: categories(), generation: "new").posterGrid)
        XCTAssertNil(selected.reconciled(categories: [], generation: "old").posterGrid)
    }
}

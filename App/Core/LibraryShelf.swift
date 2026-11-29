import Foundation

struct LibraryShelf: Identifiable, Sendable {
    let id: String
    let categoryID: String?
    let name: String?
    let count: Int
    let channels: [Channel]
}

extension LibraryRepository {
    /// A visible shelf requests only its own first twenty original records.
    func shelfPreview(_ source: LibrarySource, category: LibraryCategory?) async throws -> LibraryShelf {
        try Task.checkCancellation()
        let page = try await page(source, categoryID: category?.id, limit: 20)
        return LibraryShelf(id: category?.id ?? "all:", categoryID: category?.id, name: category?.name,
                            count: page.total, channels: page.channels)
    }
}

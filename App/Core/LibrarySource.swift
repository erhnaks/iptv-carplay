import Foundation

/// The in-memory path is a fallback when local cache storage is unavailable.
enum LibrarySource: Sendable {
    case stored(CatalogSnapshot)
    case memory(LibrarySection)

    var generation: String {
        switch self { case .stored(let value): value.generation; case .memory(let value): value.generation }
    }

    var count: Int {
        switch self { case .stored(let value): value.count; case .memory(let value): value.channels.count }
    }
    var categories: [LibraryCategory] {
        switch self { case .stored(let value): value.categories; case .memory(let value): value.categories }
    }
    var warningCount: Int {
        switch self { case .stored(let value): value.warningCount; case .memory(let value): value.warningCount }
    }
    var headerAttributes: [String: String] {
        switch self { case .stored(let value): value.headerAttributes; case .memory(let value): value.headerAttributes }
    }
    var detailMetadata: Data? {
        switch self { case .stored(let value): value.detailMetadata; case .memory(let value): value.detailMetadata }
    }
    var isFresh: Bool {
        switch self { case .stored(let value): value.isFresh(); case .memory: false }
    }
}

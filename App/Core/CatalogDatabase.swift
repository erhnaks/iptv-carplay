import Foundation
import SQLite3

// Never include SQLite messages or bound values in errors: payloads contain provider secrets.
enum CatalogStoreError: Error { case database, schema, corrupt, staleSnapshot, capacity }

enum CatalogValue {
    case text(String), integer(Int64), real(Double), blob(Data)
}

/// Owned exclusively by CatalogStore's actor. Statements never escape a synchronous operation.
final class CatalogDatabase {
    private var handle: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(url: URL, maximumBytes: Int) throws {
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            if let handle { sqlite3_close(handle) }
            handle = nil
            throw CatalogStoreError.database
        }
        do {
            try execute("PRAGMA foreign_keys=ON")
            try execute("PRAGMA busy_timeout=3000")
            try execute("PRAGMA journal_mode=DELETE")
            try execute("PRAGMA synchronous=FULL")
            try execute("PRAGMA cache_size=-8192")
            let pageSize = try scalar("PRAGMA page_size")
            try execute("PRAGMA max_page_count=\(max(1, maximumBytes / max(1, pageSize)))")
            sqlite3_progress_handler(handle, 1000, { _ in Task.isCancelled ? 1 : 0 }, nil)
            guard sqlite3_create_function_v2(handle, "harbor_contains", 2, SQLITE_UTF8, nil, { context, _, values in
                guard let values, let text = values[0], let query = values[1] else {
                    sqlite3_result_int(context, 0); return
                }
                let source = CatalogDatabase.text(text)
                let needle = CatalogDatabase.text(query)
                sqlite3_result_int(context, source.localizedStandardContains(needle) ? 1 : 0)
            }, nil, nil, nil) == SQLITE_OK else { throw CatalogStoreError.database }
        } catch { sqlite3_close(handle); handle = nil; throw error }
    }

    deinit { sqlite3_close(handle) }

    private static func text(_ value: OpaquePointer) -> String {
        guard let bytes = sqlite3_value_text(value) else { return "" }
        return String(decoding: UnsafeBufferPointer(start: bytes, count: Int(sqlite3_value_bytes(value))), as: UTF8.self)
    }

    func statement<T>(_ sql: String, _ operation: (OpaquePointer) throws -> T) throws -> T {
        try Task.checkCancellation()
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw CatalogStoreError.database
        }
        defer { sqlite3_finalize(statement) }
        return try operation(statement)
    }

    func bind(_ values: [CatalogValue], to statement: OpaquePointer) throws {
        sqlite3_reset(statement)
        sqlite3_clear_bindings(statement)
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            let code: Int32
            switch value {
            case .text(let text):
                code = text.utf8CString.withUnsafeBufferPointer {
                    sqlite3_bind_text(statement, position, $0.baseAddress, Int32($0.count - 1), transient)
                }
            case .integer(let number): code = sqlite3_bind_int64(statement, position, number)
            case .real(let number): code = sqlite3_bind_double(statement, position, number)
            case .blob(let data):
                code = data.withUnsafeBytes { sqlite3_bind_blob(statement, position, $0.baseAddress, Int32($0.count), transient) }
            }
            guard code == SQLITE_OK else { throw CatalogStoreError.database }
        }
    }

    func step(_ statement: OpaquePointer) throws -> Bool {
        try Task.checkCancellation()
        switch sqlite3_step(statement) {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        case SQLITE_FULL: throw CatalogStoreError.capacity
        default:
            try Task.checkCancellation()
            throw CatalogStoreError.database
        }
    }

    func execute(_ sql: String, _ values: [CatalogValue] = []) throws {
        try statement(sql) { statement in
            try bind(values, to: statement)
            while try step(statement) {}
        }
    }

    func scalar(_ sql: String, _ values: [CatalogValue] = []) throws -> Int {
        try statement(sql) { statement in
            try bind(values, to: statement)
            guard try step(statement) else { return 0 }
            return Int(sqlite3_column_int64(statement, 0))
        }
    }

    func transaction<T>(_ operation: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try operation()
            try Task.checkCancellation()
            try execute("COMMIT")
            return result
        } catch {
            // Cancellation also aborts our helpers. Rollback must bypass that check.
            sqlite3_progress_handler(handle, 0, nil, nil)
            sqlite3_exec(handle, "ROLLBACK", nil, nil, nil)
            sqlite3_progress_handler(handle, 1000, { _ in Task.isCancelled ? 1 : 0 }, nil)
            throw error
        }
    }

    static func string(_ statement: OpaquePointer, _ column: Int32) -> String {
        guard let bytes = sqlite3_column_text(statement, column) else { return "" }
        return String(decoding: UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(statement, column))), as: UTF8.self)
    }

    static func data(_ statement: OpaquePointer, _ column: Int32) -> Data {
        guard let bytes = sqlite3_column_blob(statement, column) else { return Data() }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))
    }
}

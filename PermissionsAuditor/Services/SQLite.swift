import Foundation
import SQLite3

enum SQLiteError: Error, CustomStringConvertible {
    case open(String)
    case prepare(String)

    var description: String {
        switch self {
        case .open(let m): return "SQLite open failed: \(m)"
        case .prepare(let m): return "SQLite prepare failed: \(m)"
        }
    }
}

/// Minimal read-only SQLite wrapper (LOGIC §3).
final class SQLiteDB {
    private var handle: OpaquePointer?

    init(readOnlyPath path: String) throws {
        let rc = sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY, nil)
        guard rc == SQLITE_OK else {
            let msg = handle != nil ? String(cString: sqlite3_errmsg(handle)) : "code \(rc)"
            sqlite3_close(handle)
            handle = nil
            throw SQLiteError.open(msg)
        }
    }

    deinit {
        if handle != nil { sqlite3_close(handle) }
    }

    /// Column names of a table via `PRAGMA table_info` (schema-agnostic, LOGIC §3).
    func columns(of table: String) -> [String] {
        guard let stmt = try? SQLiteStatement(db: handle, sql: "PRAGMA table_info(\(table))") else {
            return []
        }
        var names: [String] = []
        while stmt.step() {
            // PRAGMA table_info columns: cid, name, type, notnull, dflt_value, pk
            if let name = stmt.text(1) { names.append(name) }
        }
        return names
    }

    func prepare(_ sql: String) throws -> SQLiteStatement {
        try SQLiteStatement(db: handle, sql: sql)
    }
}

/// A prepared statement with typed, null-aware column accessors.
final class SQLiteStatement {
    private var stmt: OpaquePointer?

    init(db: OpaquePointer?, sql: String) throws {
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK else {
            let msg = db != nil ? String(cString: sqlite3_errmsg(db)) : "code \(rc)"
            throw SQLiteError.prepare(msg)
        }
    }

    deinit {
        if stmt != nil { sqlite3_finalize(stmt) }
    }

    /// Advance to the next row. Returns false when done.
    func step() -> Bool {
        sqlite3_step(stmt) == SQLITE_ROW
    }

    func isNull(_ index: Int32) -> Bool {
        sqlite3_column_type(stmt, index) == SQLITE_NULL
    }

    func text(_ index: Int32) -> String? {
        guard !isNull(index), let c = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: c)
    }

    func int(_ index: Int32) -> Int? {
        guard !isNull(index) else { return nil }
        return Int(sqlite3_column_int64(stmt, index))
    }

    func blob(_ index: Int32) -> Data? {
        guard !isNull(index), let bytes = sqlite3_column_blob(stmt, index) else { return nil }
        let count = Int(sqlite3_column_bytes(stmt, index))
        return Data(bytes: bytes, count: count)
    }
}

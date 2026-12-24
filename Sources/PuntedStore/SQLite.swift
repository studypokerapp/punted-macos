import Foundation
import SQLite3

public struct SQLError: LocalizedError {
    public let message: String
    public var errorDescription: String? { "Database error: \(message)" }
}

private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// A small wrapper over the system SQLite. Not thread safe: Library serialises access.
final class SQLite {
    private var db: OpaquePointer?

    init(path: String) throws {
        guard sqlite3_open(path, &db) == SQLITE_OK else { throw SQLError(message: "can't open \(path)") }
        try exec("PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON; PRAGMA synchronous=NORMAL;")
    }
    deinit { sqlite3_close(db) }

    private var error: SQLError { SQLError(message: String(cString: sqlite3_errmsg(db))) }

    func exec(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw error }
    }

    /// Runs a statement with bound values and returns its rows.
    @discardableResult
    func run(_ sql: String, _ values: [Any?] = []) throws -> [Row] {
        var statement: OpaquePointer?
        if let cached = cache[sql] { statement = cached }
        else {
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw error }
            cache[sql] = statement
        }
        defer { sqlite3_reset(statement); sqlite3_clear_bindings(statement) }

        for (i, value) in values.enumerated() {
            let at = Int32(i + 1)
            switch value {
            case nil: sqlite3_bind_null(statement, at)
            case let v as Int: sqlite3_bind_int64(statement, at, Int64(v))
            case let v as Bool: sqlite3_bind_int64(statement, at, v ? 1 : 0)
            case let v as Double: sqlite3_bind_double(statement, at, v)
            case let v as String: sqlite3_bind_text(statement, at, v, -1, transient)
            default: throw SQLError(message: "unsupported value")
            }
        }

        var rows: [Row] = []
        let columns = sqlite3_column_count(statement)
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                var row = Row()
                for c in 0..<columns {
                    let name = String(cString: sqlite3_column_name(statement, c))
                    switch sqlite3_column_type(statement, c) {
                    case SQLITE_INTEGER: row.values[name] = Int(sqlite3_column_int64(statement, c))
                    case SQLITE_FLOAT: row.values[name] = sqlite3_column_double(statement, c)
                    case SQLITE_TEXT: row.values[name] = String(cString: sqlite3_column_text(statement, c))
                    default: break
                    }
                }
                rows.append(row)
            case SQLITE_DONE: return rows
            default: throw error
            }
        }
    }

    private var cache: [String: OpaquePointer?] = [:]

    func transaction(_ body: () throws -> Void) throws {
        try exec("BEGIN IMMEDIATE")
        do { try body(); try exec("COMMIT") } catch { try? exec("ROLLBACK"); throw error }
    }

    var changes: Int { Int(sqlite3_changes(db)) }
}

public struct Row: @unchecked Sendable {
    var values: [String: Any] = [:]
    public func string(_ k: String) -> String? { values[k] as? String }
    public func int(_ k: String) -> Int? { values[k] as? Int }
    public func double(_ k: String) -> Double? { values[k] as? Double ?? (values[k] as? Int).map(Double.init) }
    public func bool(_ k: String) -> Bool { int(k) == 1 }
}

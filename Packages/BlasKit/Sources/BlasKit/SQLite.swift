import Foundation
import SQLite3

public struct SQLiteError: Error, CustomStringConvertible {
    public let code: Int32
    public let message: String
    public let sql: String
    public var description: String { "SQLite \(code): \(message) in: \(sql.prefix(200))" }
}

public enum SQLValue: Equatable, Sendable {
    case null, int(Int64), real(Double), text(String), blob(Data)
}

public protocol SQLBindable { var sqlValue: SQLValue { get } }
extension Int: SQLBindable { public var sqlValue: SQLValue { .int(Int64(self)) } }
extension Int64: SQLBindable { public var sqlValue: SQLValue { .int(self) } }
extension Double: SQLBindable { public var sqlValue: SQLValue { .real(self) } }
extension Bool: SQLBindable { public var sqlValue: SQLValue { .int(self ? 1 : 0) } }
extension String: SQLBindable { public var sqlValue: SQLValue { .text(self) } }
extension Data: SQLBindable { public var sqlValue: SQLValue { .blob(self) } }
extension Date: SQLBindable { public var sqlValue: SQLValue { .real(timeIntervalSince1970) } }
extension SQLValue: SQLBindable { public var sqlValue: SQLValue { self } }

public struct SQLRow: Sendable {
    let columns: [String: Int]
    let values: [SQLValue]

    public subscript(_ name: String) -> SQLValue { columns[name].map { values[$0] } ?? .null }

    public func int(_ name: String) -> Int64 {
        switch self[name] {
        case .int(let v): v
        case .real(let v): Int64(v)
        default: 0
        }
    }
    public func double(_ name: String) -> Double {
        switch self[name] {
        case .real(let v): v
        case .int(let v): Double(v)
        default: 0
        }
    }
    public func text(_ name: String) -> String { if case .text(let v) = self[name] { v } else { "" } }
    public func optionalText(_ name: String) -> String? {
        if case .text(let v) = self[name], !v.isEmpty { v } else { nil }
    }
    public func optionalInt(_ name: String) -> Int64? { if case .int(let v) = self[name] { v } else { nil } }
    public func date(_ name: String) -> Date? {
        switch self[name] {
        case .real(let v): Date(timeIntervalSince1970: v)
        case .int(let v): Date(timeIntervalSince1970: Double(v))
        default: nil
        }
    }
    public func data(_ name: String) -> Data? { if case .blob(let v) = self[name] { v } else { nil } }
}

/// One SQLite connection. Not thread-safe: the actor that owns it is the only one to touch it.
public final class SQLite {
    public let path: String
    private var handle: OpaquePointer?
    private var statements: [String: OpaquePointer] = [:]
    private var depth = 0
    public private(set) var ran = 0

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(path: String, readOnly: Bool = false) throws {
        self.path = path
        let flags = (readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE) | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(path, &handle, flags, nil) == SQLITE_OK else {
            let error = failure("open \(path)")
            sqlite3_close_v2(handle)
            throw error
        }
        sqlite3_busy_timeout(handle, 5000)
        sqlite3_extended_result_codes(handle, 1)
        // A backup has no write-ahead log beside it, and a connection that may only read can't make one: it opens the
        // file as one that may write, and never does.
        if readOnly, sqlite3_exec(handle, "SELECT 1 FROM sqlite_master LIMIT 1", nil, nil, nil) & 0xff == SQLITE_CANTOPEN {
            sqlite3_close_v2(handle)
            handle = nil
            guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else {
                let error = failure("open \(path)")
                sqlite3_close_v2(handle)
                throw error
            }
            sqlite3_busy_timeout(handle, 5000)
            sqlite3_extended_result_codes(handle, 1)
            try script("PRAGMA query_only = 1")
        }
    }

    deinit { close() }

    public func close() {
        for statement in statements.values { sqlite3_finalize(statement) }
        statements = [:]
        if let handle { sqlite3_close_v2(handle) }
        handle = nil
    }

    /// Gives back the pages kept of the file.
    public func releaseMemory() { sqlite3_db_release_memory(handle) }

    private func failure(_ sql: String) -> SQLiteError {
        SQLiteError(code: handle.map(sqlite3_extended_errcode) ?? SQLITE_MISUSE,
                    message: handle.map { String(cString: sqlite3_errmsg($0)) } ?? "closed", sql: sql)
    }

    /// Several statements without arguments (a schema).
    public func script(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw failure(sql) }
    }

    private func prepared(_ sql: String, _ arguments: [SQLBindable?]) throws -> OpaquePointer {
        ran += 1
        let statement: OpaquePointer
        if let kept = statements[sql] {
            statement = kept
        } else {
            var made: OpaquePointer?
            guard sqlite3_prepare_v3(handle, sql, -1, UInt32(SQLITE_PREPARE_PERSISTENT), &made, nil) == SQLITE_OK, let made else {
                throw failure(sql)
            }
            // Queries with a varying number of placeholders would otherwise pile up.
            if statements.count > 300 {
                for old in statements.values { sqlite3_finalize(old) }
                statements = [:]
            }
            statements[sql] = made
            statement = made
        }
        sqlite3_reset(statement)
        sqlite3_clear_bindings(statement)
        for (offset, argument) in arguments.enumerated() {
            let index = Int32(offset + 1)
            let result: Int32
            switch argument?.sqlValue ?? .null {
            case .null: result = sqlite3_bind_null(statement, index)
            case .int(let v): result = sqlite3_bind_int64(statement, index, v)
            case .real(let v): result = sqlite3_bind_double(statement, index, v)
            case .text(let v): result = sqlite3_bind_text(statement, index, v, -1, Self.transient)
            case .blob(let v):
                result = v.isEmpty ? sqlite3_bind_zeroblob(statement, index, 0)
                    : v.withUnsafeBytes { sqlite3_bind_blob(statement, index, $0.baseAddress, Int32(v.count), Self.transient) }
            }
            guard result == SQLITE_OK else { throw failure(sql) }
        }
        return statement
    }

    /// Runs a statement and returns how many rows it changed.
    @discardableResult
    public func run(_ sql: String, _ arguments: SQLBindable?...) throws -> Int { try run(sql, with: arguments) }

    @discardableResult
    public func run(_ sql: String, with arguments: [SQLBindable?]) throws -> Int {
        let statement = try prepared(sql, arguments)
        defer { sqlite3_reset(statement) }
        var step = sqlite3_step(statement)
        while step == SQLITE_ROW { step = sqlite3_step(statement) }
        guard step == SQLITE_DONE else { throw failure(sql) }
        return Int(sqlite3_changes(handle))
    }

    public var lastInsertID: Int64 { sqlite3_last_insert_rowid(handle) }

    public func rows(_ sql: String, _ arguments: SQLBindable?...) throws -> [SQLRow] { try rows(sql, with: arguments) }

    public func rows(_ sql: String, with arguments: [SQLBindable?]) throws -> [SQLRow] {
        var found: [SQLRow] = []
        try forEach(sql, with: arguments) { found.append($0) }
        return found
    }

    public func forEach(_ sql: String, with arguments: [SQLBindable?] = [], _ body: (SQLRow) throws -> Void) throws {
        let statement = try prepared(sql, arguments)
        defer { sqlite3_reset(statement) }
        let count = sqlite3_column_count(statement)
        var columns: [String: Int] = [:]
        for i in 0..<count { columns[String(cString: sqlite3_column_name(statement, i))] = Int(i) }
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE { return }
            guard step == SQLITE_ROW else { throw failure(sql) }
            var values: [SQLValue] = []
            values.reserveCapacity(Int(count))
            for i in 0..<count {
                switch sqlite3_column_type(statement, i) {
                case SQLITE_INTEGER: values.append(.int(sqlite3_column_int64(statement, i)))
                case SQLITE_FLOAT: values.append(.real(sqlite3_column_double(statement, i)))
                case SQLITE_TEXT: values.append(.text(String(cString: sqlite3_column_text(statement, i))))
                case SQLITE_BLOB:
                    let length = Int(sqlite3_column_bytes(statement, i))
                    values.append(.blob(sqlite3_column_blob(statement, i).map { Data(bytes: $0, count: length) } ?? Data()))
                default: values.append(.null)
                }
            }
            try body(SQLRow(columns: columns, values: values))
        }
    }

    public func first(_ sql: String, _ arguments: SQLBindable?...) throws -> SQLRow? { try rows(sql, with: arguments).first }

    public func count(_ sql: String, _ arguments: SQLBindable?...) throws -> Int {
        guard let row = try rows(sql, with: arguments).first else { return 0 }
        if case .int(let v)? = row.values.first { return Int(v) }
        return 0
    }

    /// All of `body` or none of it. A transaction inside another joins it.
    public func transaction<T>(_ body: () throws -> T) throws -> T {
        if depth > 0 { return try body() }
        try script("BEGIN IMMEDIATE")
        depth += 1
        defer { depth -= 1 }
        do {
            let value = try body()
            try script("COMMIT")
            return value
        } catch {
            try? script("ROLLBACK")
            throw error
        }
    }
}

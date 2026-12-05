import Foundation
#if canImport(SQLite3)
import SQLite3
#else
import CSQLite
#endif

/// Envoltorio mínimo de SQLite: abrir, ejecutar, preparar y leer filas.
/// No es seguro usarlo desde varios hilos a la vez; `NavIndex` lo protege con un candado.
final class SQLiteDB {
    struct Failure: Error, CustomStringConvertible {
        var message: String
        var description: String { "SQLite: \(message)" }
    }

    private(set) var handle: OpaquePointer?

    init(path: String, readOnly: Bool) throws {
        let flags = readOnly
            ? SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
            : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX
        var db: OpaquePointer?
        let code = sqlite3_open_v2(path, &db, flags, nil)
        guard code == SQLITE_OK, let db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "no se pudo abrir \(path)"
            sqlite3_close(db)
            throw Failure(message: message)
        }
        handle = db
    }

    deinit {
        sqlite3_close(handle)
    }

    var lastError: String {
        handle.map { String(cString: sqlite3_errmsg($0)) } ?? "sin conexión"
    }

    func execute(_ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(handle, sql, nil, nil, &error) == SQLITE_OK else {
            let message = error.map { String(cString: $0) } ?? lastError
            sqlite3_free(error)
            throw Failure(message: message)
        }
    }

    func prepare(_ sql: String) throws -> Statement {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw Failure(message: "\(lastError) en «\(sql.prefix(80))»")
        }
        return Statement(db: self, stmt: stmt)
    }

    func transaction(_ body: () throws -> Void) throws {
        try execute("BEGIN")
        do {
            try body()
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }
}

/// Una sentencia preparada. Los parámetros se numeran desde 1, las columnas desde 0.
final class Statement {
    private unowned let db: SQLiteDB
    private let stmt: OpaquePointer

    fileprivate init(db: SQLiteDB, stmt: OpaquePointer) {
        self.db = db
        self.stmt = stmt
    }

    deinit {
        sqlite3_finalize(stmt)
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    func bind(_ values: [SQLValue]) {
        sqlite3_reset(stmt)
        sqlite3_clear_bindings(stmt)
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            switch value {
            case .null: sqlite3_bind_null(stmt, index)
            case .int(let v): sqlite3_bind_int64(stmt, index, Int64(v))
            case .double(let v): sqlite3_bind_double(stmt, index, v)
            case .text(let v): sqlite3_bind_text(stmt, index, v, -1, Statement.transient)
            case .blob(let v):
                _ = v.withUnsafeBytes { raw in
                    sqlite3_bind_blob(stmt, index, raw.baseAddress, Int32(raw.count), Statement.transient)
                }
            }
        }
    }

    /// Ejecuta una sentencia que no devuelve filas.
    func run(_ values: [SQLValue] = []) throws {
        bind(values)
        let code = sqlite3_step(stmt)
        guard code == SQLITE_DONE || code == SQLITE_ROW else {
            throw SQLiteDB.Failure(message: db.lastError)
        }
    }

    /// Recorre las filas del resultado.
    func query(_ values: [SQLValue] = [], _ row: (Row) throws -> Void) throws {
        bind(values)
        while true {
            let code = sqlite3_step(stmt)
            if code == SQLITE_DONE { return }
            guard code == SQLITE_ROW else { throw SQLiteDB.Failure(message: db.lastError) }
            try row(Row(stmt: stmt))
        }
    }

    struct Row {
        let stmt: OpaquePointer

        func int(_ column: Int32) -> Int { Int(sqlite3_column_int64(stmt, column)) }
        func double(_ column: Int32) -> Double { sqlite3_column_double(stmt, column) }
        func text(_ column: Int32) -> String? {
            guard let c = sqlite3_column_text(stmt, column) else { return nil }
            return String(cString: c)
        }
        func blob(_ column: Int32) -> Data? {
            guard let p = sqlite3_column_blob(stmt, column) else { return nil }
            return Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, column)))
        }
    }
}

enum SQLValue {
    case null
    case int(Int)
    case double(Double)
    case text(String)
    case blob(Data)

    static func optionalText(_ s: String?) -> SQLValue { s.map(SQLValue.text) ?? .null }
}

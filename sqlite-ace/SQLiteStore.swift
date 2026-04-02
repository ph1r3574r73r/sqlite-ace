//
//  SQLiteStore.swift
//  sqlite-ace
//

import Foundation
import SQLite3

enum SQLiteStoreError: LocalizedError {
    case openFailed(String)
    case prepareFailed(String)
    case executionFailed(String)

    var errorDescription: String? {
        switch self {
        case .openFailed(let m), .prepareFailed(let m), .executionFailed(let m):
            return m
        }
    }
}

enum SQLExecutionOutcome {
    case rows(columns: [String], rows: [[String]])
    case change(message: String)
}

/// Low-level SQLite access; caller must use from one serial context (e.g. `@MainActor`).
struct SQLiteStore {
    private let db: OpaquePointer

    init(db: OpaquePointer) {
        self.db = db
    }

    static func open(path: String) throws -> SQLiteStore {
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &handle, flags, nil)
        guard rc == SQLITE_OK, let db = handle else {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            if let h = handle { sqlite3_close(h) }
            throw SQLiteStoreError.openFailed(msg)
        }
        sqlite3_busy_timeout(db, 5_000)
        return SQLiteStore(db: db)
    }

    func close() {
        sqlite3_close(db)
    }

    func tableNames() throws -> [String] {
        let sql = """
        SELECT name FROM sqlite_master
        WHERE type IN ('table', 'view') AND name NOT LIKE 'sqlite_%'
        ORDER BY name COLLATE NOCASE
        """
        let outcome = try execute(sql)
        switch outcome {
        case .rows(_, let rows):
            return rows.compactMap { $0.first }
        case .change:
            return []
        }
    }

    func execute(_ sql: String) throws -> SQLExecutionOutcome {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }

        let columnCount = Int(sqlite3_column_count(s))
        var columnNames: [String] = []
        for i in 0..<columnCount {
            if let name = sqlite3_column_name(s, Int32(i)) {
                columnNames.append(String(cString: name))
            } else {
                columnNames.append("")
            }
        }

        var dataRows: [[String]] = []
        while true {
            let step = sqlite3_step(s)
            if step == SQLITE_ROW {
                var row: [String] = []
                row.reserveCapacity(columnCount)
                for i in 0..<columnCount {
                    row.append(stringValue(stmt: s, column: Int32(i)))
                }
                dataRows.append(row)
            } else if step == SQLITE_DONE {
                break
            } else {
                throw SQLiteStoreError.executionFailed(String(cString: sqlite3_errmsg(db)))
            }
        }

        if columnCount > 0 {
            return .rows(columns: columnNames, rows: dataRows)
        }

        let changes = Int(sqlite3_changes(db))
        return .change(message: "Query finished. Rows affected: \(changes).")
    }

    // MARK: - Table browse (sort / filter / page / edit)

    struct TableSchema: Equatable {
        let columns: [String]
        let isWithoutRowid: Bool
    }

    func tableSchema(table name: String) throws -> TableSchema {
        let q = Self.quoteIdentifier(name)
        var cols = try loadColumnNamesViaTableXInfo(quotedTable: q)
        if cols.isEmpty {
            cols = try loadColumnNamesViaTableInfo(quotedTable: q)
        }
        if cols.isEmpty {
            throw SQLiteStoreError.executionFailed("Could not read columns for table \(name).")
        }
        let withoutRowid = try tableIsWithoutRowid(name)
        return TableSchema(columns: cols, isWithoutRowid: withoutRowid)
    }

    private func loadColumnNamesViaTableXInfo(quotedTable: String) throws -> [String] {
        let outcome = try execute("PRAGMA table_xinfo(\(quotedTable))")
        switch outcome {
        case .rows(let headers, let dataRows):
            guard let nameIdx = headers.firstIndex(of: "name") else { return [] }
            guard let cidIdx = headers.firstIndex(of: "cid") else { return [] }
            let hiddenIdx = headers.firstIndex(of: "hidden")
            let sorted = dataRows.sorted {
                let a = Int64($0[safe: cidIdx] ?? "") ?? 0
                let b = Int64($1[safe: cidIdx] ?? "") ?? 0
                return a < b
            }
            var cols: [String] = []
            for row in sorted {
                if let h = hiddenIdx, let hv = row[safe: h], hv != "0" { continue }
                if let n = row[safe: nameIdx], !n.isEmpty { cols.append(n) }
            }
            return cols
        case .change:
            return []
        }
    }

    private func loadColumnNamesViaTableInfo(quotedTable: String) throws -> [String] {
        let outcome = try execute("PRAGMA table_info(\(quotedTable))")
        switch outcome {
        case .rows(let headers, let dataRows):
            guard let nameIdx = headers.firstIndex(of: "name") else { return [] }
            guard let cidIdx = headers.firstIndex(of: "cid") else { return [] }
            let sorted = dataRows.sorted {
                let a = Int64($0[safe: cidIdx] ?? "") ?? 0
                let b = Int64($1[safe: cidIdx] ?? "") ?? 0
                return a < b
            }
            return sorted.compactMap { $0[safe: nameIdx] }.filter { !$0.isEmpty }
        case .change:
            return []
        }
    }

    func countTableRows(table name: String, schema: TableSchema, filter: String) throws -> Int {
        let whereSQL = Self.makeWhereClause(columnNames: schema.columns, filter: filter)
        let sql = "SELECT COUNT(*) FROM \(Self.quoteIdentifier(name))\(whereSQL.clause)"
        let rows = try executeQuery(sql, binds: whereSQL.binds)
        guard let first = rows.first, let n = Int64(first[0]) else { return 0 }
        return Int(n)
    }

    /// Fetches a page of data. When `schema.isWithoutRowid` is false, `rowids` contains SQLite rowids for updates.
    func fetchTablePage(
        table name: String,
        schema: TableSchema,
        filter: String,
        sortColumn: String?,
        sortDescending: Bool,
        limit: Int,
        offset: Int
    ) throws -> (columns: [String], rows: [[String]], rowids: [Int64?]) {
        let whereSQL = Self.makeWhereClause(columnNames: schema.columns, filter: filter)
        let orderCol = sortedColumn(from: sortColumn, schema: schema)
        let orderSQL: String
        if let orderCol {
            orderSQL = " ORDER BY \(Self.quoteIdentifier(orderCol)) \(sortDescending ? "DESC" : "ASC")"
        } else {
            orderSQL = ""
        }
        let lim = max(0, min(limit, 50_000))
        let off = max(0, offset)
        let tq = Self.quoteIdentifier(name)

        if schema.isWithoutRowid {
            let sql =
                "SELECT \(schema.columns.map { Self.quoteIdentifier($0) }.joined(separator: ", ")) FROM \(tq)\(whereSQL.clause)\(orderSQL) LIMIT \(lim) OFFSET \(off)"
            let data = try executeQuery(sql, binds: whereSQL.binds)
            return (schema.columns, data, Array(repeating: nil, count: data.count))
        }

        let inner =
            "SELECT rowid AS __sa_rid, \(schema.columns.map { Self.quoteIdentifier($0) }.joined(separator: ", ")) FROM \(tq)\(whereSQL.clause)\(orderSQL) LIMIT \(lim) OFFSET \(off)"
        let data = try executeQuery(inner, binds: whereSQL.binds)
        var rowids: [Int64?] = []
        rowids.reserveCapacity(data.count)
        var displayRows: [[String]] = []
        displayRows.reserveCapacity(data.count)
        for row in data {
            if row.isEmpty {
                rowids.append(nil)
                displayRows.append([])
                continue
            }
            let rid = Int64(row[0])
            rowids.append(rid)
            displayRows.append(Array(row.dropFirst()))
        }
        return (schema.columns, displayRows, rowids)
    }

    func updateCell(table name: String, rowid: Int64, column: String, schema: TableSchema, displayValue: String) throws {
        guard !schema.isWithoutRowid else {
            throw SQLiteStoreError.executionFailed("This table has no rowid; editing is not supported.")
        }
        guard schema.columns.contains(column) else {
            throw SQLiteStoreError.executionFailed("Unknown column \(column).")
        }
        let sql =
            "UPDATE \(Self.quoteIdentifier(name)) SET \(Self.quoteIdentifier(column)) = ? WHERE rowid = ?"
        try executeUpdate(sql, binds: [.text(displayValue), .int64(rowid)])
    }

    // MARK: - Private SQL helpers

    private enum BindValue {
        case text(String)
        case int64(Int64)
    }

    private func executeQuery(_ sql: String, binds: [BindValue]) throws -> [[String]] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        try bindAll(s, binds: binds)
        let colCount = Int(sqlite3_column_count(s))
        var out: [[String]] = []
        while true {
            let step = sqlite3_step(s)
            if step == SQLITE_ROW {
                var row: [String] = []
                row.reserveCapacity(colCount)
                for i in 0..<colCount {
                    row.append(stringValue(stmt: s, column: Int32(i)))
                }
                out.append(row)
            } else if step == SQLITE_DONE {
                break
            } else {
                throw SQLiteStoreError.executionFailed(String(cString: sqlite3_errmsg(db)))
            }
        }
        return out
    }

    private func executeUpdate(_ sql: String, binds: [BindValue]) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        try bindAll(s, binds: binds)
        let step = sqlite3_step(s)
        guard step == SQLITE_DONE else {
            throw SQLiteStoreError.executionFailed(String(cString: sqlite3_errmsg(db)))
        }
        if sqlite3_changes(db) == 0 {
            throw SQLiteStoreError.executionFailed("No row was updated (row may have been deleted).")
        }
    }

    private func bindAll(_ s: OpaquePointer?, binds: [BindValue]) throws {
        var idx: Int32 = 1
        for b in binds {
            let rc: Int32
            switch b {
            case .text(let t):
                rc = sqlite3_bind_text(s, idx, t, -1, SQLITE_TRANSIENT)
            case .int64(let v):
                rc = sqlite3_bind_int64(s, idx, v)
            }
            guard rc == SQLITE_OK else {
                throw SQLiteStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
            }
            idx += 1
        }
    }

    private func tableIsWithoutRowid(_ name: String) throws -> Bool {
        let outcome = try execute(
            "SELECT sql FROM sqlite_master WHERE type IN ('table','view') AND name = \(Self.quoteStringLiteral(name)) LIMIT 1"
        )
        switch outcome {
        case .rows(_, let rows):
            guard let sql = rows.first?.first?.uppercased() else { return false }
            return sql.contains("WITHOUT ROWID")
        case .change:
            return false
        }
    }

    private func sortedColumn(from sortColumn: String?, schema: TableSchema) -> String? {
        guard let s = sortColumn, schema.columns.contains(s) else { return nil }
        return s
    }

    private struct WhereClause {
        let clause: String
        let binds: [BindValue]
    }

    private static func makeWhereClause(columnNames: [String], filter: String) -> WhereClause {
        let trimmed = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return WhereClause(clause: "", binds: [])
        }
        let pattern = "%" + likeEscaped(trimmed) + "%"
        var parts: [String] = []
        var binds: [BindValue] = []
        for col in columnNames {
            parts.append("CAST(\(quoteIdentifier(col)) AS TEXT) LIKE ? ESCAPE '\\'")
            binds.append(.text(pattern))
        }
        return WhereClause(clause: " WHERE (" + parts.joined(separator: " OR ") + ")", binds: binds)
    }

    private static func likeEscaped(_ s: String) -> String {
        s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    private static func quoteIdentifier(_ name: String) -> String {
        "\"\(name.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    private static func quoteStringLiteral(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "''"))'"
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        guard index >= 0, index < count else { return nil }
        return self[index]
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private func stringValue(stmt: OpaquePointer?, column: Int32) -> String {
    guard let stmt else { return "" }
    switch sqlite3_column_type(stmt, column) {
    case SQLITE_INTEGER:
        return String(sqlite3_column_int64(stmt, column))
    case SQLITE_FLOAT:
        return String(sqlite3_column_double(stmt, column))
    case SQLITE_BLOB:
        let len = sqlite3_column_bytes(stmt, column)
        guard let bytes = sqlite3_column_blob(stmt, column), len > 0 else { return "" }
        return "(blob \(len) bytes)"
    case SQLITE_NULL:
        return ""
    default:
        if let c = sqlite3_column_text(stmt, column) {
            return String(cString: c)
        }
        return ""
    }
}

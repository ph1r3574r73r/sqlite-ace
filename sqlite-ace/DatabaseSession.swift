//
//  DatabaseSession.swift
//  sqlite-ace
//

import Combine
import Foundation

struct TableBrowseResult: Equatable {
    let tableName: String
    let schema: SQLiteStore.TableSchema
    let columns: [String]
    let rows: [[String]]
    let rowids: [Int64?]
    let totalMatching: Int

    var canEditCells: Bool { !schema.isWithoutRowid }
}

@MainActor
final class DatabaseSession: ObservableObject {
    @Published private(set) var fileURL: URL?
    @Published private(set) var tables: [String] = []
    @Published var lastError: String?
    @Published var lastExecutionSummary: String?

    private var store: SQLiteStore?
    private var securityScopedActive = false

    var isOpen: Bool { store != nil }

    func open(url: URL) {
        close()
        lastError = nil
        lastExecutionSummary = nil

        let scoped = url.startAccessingSecurityScopedResource()
        securityScopedActive = scoped

        let path: String
        if url.isFileURL {
            path = url.path
        } else {
            lastError = "Only file URLs are supported."
            if scoped { url.stopAccessingSecurityScopedResource() }
            securityScopedActive = false
            return
        }

        do {
            let s = try SQLiteStore.open(path: path)
            store = s
            fileURL = url
            tables = try s.tableNames()
        } catch {
            store = nil
            fileURL = nil
            tables = []
            lastError = error.localizedDescription
            if scoped {
                url.stopAccessingSecurityScopedResource()
                securityScopedActive = false
            }
        }
    }

    func close() {
        if let url = fileURL, securityScopedActive {
            url.stopAccessingSecurityScopedResource()
        }
        securityScopedActive = false
        store?.close()
        store = nil
        fileURL = nil
        tables = []
        lastExecutionSummary = nil
    }

    func refreshTables() {
        guard let store else { return }
        do {
            tables = try store.tableNames()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func previewTable(_ name: String, limit: Int = 500) throws -> (columns: [String], rows: [[String]]) {
        guard let store else {
            throw SQLiteStoreError.openFailed("No database open.")
        }
        let safeName = quoteIdentifier(name)
        let sql = "SELECT * FROM \(safeName) LIMIT \(max(1, min(limit, 10_000)))"
        let outcome = try store.execute(sql)
        switch outcome {
        case .rows(let cols, let rows):
            return (cols, rows)
        case .change:
            return ([], [])
        }
    }

    /// Full browse: filter (OR across columns), sort, pagination, rowids for editing when available.
    func loadTableBrowse(
        table name: String,
        filter: String,
        sortColumn: String?,
        sortDescending: Bool,
        page: Int,
        pageSize: Int,
        cachedSchema: SQLiteStore.TableSchema?
    ) throws -> TableBrowseResult {
        guard let store else {
            throw SQLiteStoreError.openFailed("No database open.")
        }
        let schema = try cachedSchema ?? store.tableSchema(table: name)
        let size = max(1, min(pageSize, 10_000))
        let pageIdx = max(1, page)
        let offset = (pageIdx - 1) * size
        let total = try store.countTableRows(table: name, schema: schema, filter: filter)
        let pageData = try store.fetchTablePage(
            table: name,
            schema: schema,
            filter: filter,
            sortColumn: sortColumn,
            sortDescending: sortDescending,
            limit: size,
            offset: offset
        )
        return TableBrowseResult(
            tableName: name,
            schema: schema,
            columns: pageData.columns,
            rows: pageData.rows,
            rowids: pageData.rowids,
            totalMatching: total
        )
    }

    func updateTableCell(table name: String, schema: SQLiteStore.TableSchema, rowIndex: Int, column: String, value: String, rowids: [Int64?]) throws {
        guard let store else {
            throw SQLiteStoreError.openFailed("No database open.")
        }
        guard rowIndex >= 0, rowIndex < rowids.count, let rid = rowids[rowIndex] else {
            throw SQLiteStoreError.executionFailed("Cannot resolve row for update.")
        }
        try store.updateCell(table: name, rowid: rid, column: column, schema: schema, displayValue: value)
    }

    func runSQL(_ sql: String) throws -> SQLExecutionOutcome {
        guard let store else {
            throw SQLiteStoreError.openFailed("No database open.")
        }
        let trimmed = sql.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw SQLiteStoreError.executionFailed("Empty statement.")
        }
        return try store.execute(trimmed)
    }
}

/// Escape SQLite identifier (table/column names).
private func quoteIdentifier(_ name: String) -> String {
    let escaped = name.replacingOccurrences(of: "\"", with: "\"\"")
    return "\"\(escaped)\""
}

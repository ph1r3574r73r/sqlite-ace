//
//  TableDetailView.swift
//  sqlite-ace
//

import SwiftUI

struct TableDetailView: View {
    let tableName: String
    @ObservedObject var session: DatabaseSession

    @State private var browse: TableBrowseResult?
    @State private var cachedSchema: SQLiteStore.TableSchema?
    @State private var loadError: String?
    @State private var isLoading = false

    @State private var filterText = ""
    @State private var appliedFilter = ""
    @State private var sortColumn: String?
    @State private var sortAscending = true
    @State private var page = 1
    @State private var pageSize = 100

    @State private var editTarget: CellEditTarget?
    @State private var editFieldText = ""

    var body: some View {
        Group {
            if isLoading && browse == nil {
                ProgressView("Loading…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let loadError {
                unavailable(
                    title: "Could not load table",
                    systemImage: "exclamationmark.triangle",
                    description: loadError
                )
            } else if let b = browse {
                tableContent(b)
            } else {
                ProgressView("Loading…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(tableName)
        .task(id: tableName) {
            filterText = ""
            appliedFilter = ""
            sortColumn = nil
            sortAscending = true
            page = 1
            cachedSchema = nil
            browse = nil
            loadError = nil
            await reload()
        }
        .sheet(item: $editTarget) { target in
            cellEditorSheet(for: target)
        }
    }

    @ViewBuilder
    private func tableContent(_ b: TableBrowseResult) -> some View {
        let totalPages = max(1, Int(ceil(Double(b.totalMatching) / Double(pageSize))))

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                TextField("Filter rows (matches any column)…", text: $filterText)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 200)
                    .onSubmit {
                        applyFilter()
                    }
                Button("Apply") { applyFilter() }
                Button("Clear") {
                    filterText = ""
                    appliedFilter = ""
                    page = 1
                    Task { await reload() }
                }
                .disabled(appliedFilter.isEmpty && filterText.isEmpty)

                Spacer(minLength: 16)

                Text("Page size")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("", selection: $pageSize) {
                    Text("50").tag(50)
                    Text("100").tag(100)
                    Text("250").tag(250)
                    Text("500").tag(500)
                }
                .pickerStyle(.menu)
                .frame(width: 90)
                .onChange(of: pageSize) { _ in
                    page = 1
                    Task { await reload() }
                }

                Button {
                    page = max(1, page - 1)
                    Task { await reload() }
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(page <= 1)

                Text("\(page) / \(totalPages)")
                    .font(.caption)
                    .monospacedDigit()
                    .frame(minWidth: 72)

                Button {
                    page = min(totalPages, page + 1)
                    Task { await reload() }
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(page >= totalPages)

                Button {
                    Task { await reload() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Reload")
            }
            .padding(10)

            if b.columns.isEmpty {
                unavailable(
                    title: "No columns",
                    systemImage: "tablecells",
                    description: "Could not read column list for `\(tableName)`."
                )
            } else if b.rows.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "tray")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("No rows")
                        .font(.title3)
                    Text(
                        b.totalMatching == 0 && !appliedFilter.isEmpty
                            ? "No rows match the current filter."
                            : "This page is empty."
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                SQLiteDataGrid(
                    columns: b.columns,
                    rows: b.rows,
                    sortColumn: sortColumn,
                    sortAscending: sortAscending,
                    onSort: { col, ascending in
                        sortColumn = col
                        sortAscending = ascending
                        page = 1
                        Task { await reload() }
                    },
                    onDoubleClick: { row, col in
                        guard row < b.rows.count, col < b.columns.count else { return }
                        editFieldText = b.rows[row][col]
                        editTarget = CellEditTarget(row: row, columnIndex: col)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()
            HStack(spacing: 8) {
                Text("\(b.totalMatching) row\(b.totalMatching == 1 ? "" : "s") total")
                if b.totalMatching != b.rows.count {
                    Text("(\(b.rows.count) on this page)")
                }
                Text("·")
                    .foregroundStyle(.tertiary)
                Text("\(b.columns.count) column\(b.columns.count == 1 ? "" : "s")")
                if !b.canEditCells {
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text("Read-only (no rowid)")
                        .foregroundStyle(.orange)
                }
                Spacer()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
        }
    }

    private func applyFilter() {
        appliedFilter = filterText
        page = 1
        Task { await reload() }
    }

    @ViewBuilder
    private func cellEditorSheet(for target: CellEditTarget) -> some View {
        let colName = browse?.columns[safe: target.columnIndex] ?? "?"
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                (Text("Column: ") + Text(colName).fontWeight(.semibold))
                    .font(.subheadline)
                TextEditor(text: $editFieldText)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 160)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.35)))
                if browse?.canEditCells == false {
                    Text("This table has no SQLite rowid (or is not updatable). You can copy text but not save changes from here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .frame(minWidth: 420, minHeight: 280)
            .navigationTitle("Cell value")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { editTarget = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if browse?.canEditCells == true {
                        Button("Save") {
                            Task { await saveEdit(target: target) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func unavailable(title: String, systemImage: String, description: String) -> some View {
        if #available(macOS 14.0, *) {
            ContentUnavailableView(
                title,
                systemImage: systemImage,
                description: Text(description)
            )
        } else {
            VStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text(title).font(.title3)
                Text(description)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @MainActor
    private func reload() async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            let result = try session.loadTableBrowse(
                table: tableName,
                filter: appliedFilter,
                sortColumn: sortColumn,
                sortDescending: !sortAscending,
                page: page,
                pageSize: pageSize,
                cachedSchema: cachedSchema
            )
            browse = result
            cachedSchema = result.schema
        } catch {
            loadError = error.localizedDescription
            browse = nil
        }
    }

    @MainActor
    private func saveEdit(target: CellEditTarget) async {
        guard let b = browse else { return }
        session.lastError = nil
        do {
            try session.updateTableCell(
                table: tableName,
                schema: b.schema,
                rowIndex: target.row,
                column: b.columns[target.columnIndex],
                value: editFieldText,
                rowids: b.rowids
            )
            editTarget = nil
            await reload()
        } catch {
            session.lastError = error.localizedDescription
        }
    }
}

private struct CellEditTarget: Identifiable {
    let row: Int
    let columnIndex: Int
    var id: String { "\(row)_\(columnIndex)" }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        guard index >= 0, index < count else { return nil }
        return self[index]
    }
}

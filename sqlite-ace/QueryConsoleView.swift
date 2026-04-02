//
//  QueryConsoleView.swift
//  sqlite-ace
//

import SwiftUI

struct QueryConsoleView: View {
    @ObservedObject var session: DatabaseSession
    @State private var sqlText = "SELECT sqlite_version();"
    @State private var columns: [String] = []
    @State private var rows: [[String]] = []
    @State private var statusMessage = ""
    @State private var showGrid = false
    @FocusState private var editorFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextEditor(text: $sqlText)
                .font(.system(.body, design: .monospaced))
                .focused($editorFocused)
                .frame(minHeight: 120, maxHeight: 200)
                .padding(8)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))

            HStack {
                Button("Run") { runQuery() }
                    .keyboardShortcut(.return, modifiers: [.command])
                Spacer()
            }
            .padding(.vertical, 8)

            if !statusMessage.isEmpty {
                Text(statusMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 4)
            }

            if showGrid && !columns.isEmpty {
                SQLiteDataGrid(
                    columns: columns,
                    rows: rows,
                    sortColumn: nil,
                    sortAscending: true,
                    onSort: nil,
                    onDoubleClick: nil
                )
                .frame(minHeight: 160)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding()
        .navigationTitle("SQL")
    }

    private func runQuery() {
        session.lastError = nil
        statusMessage = ""
        showGrid = false
        columns = []
        rows = []

        do {
            let outcome = try session.runSQL(sqlText)
            switch outcome {
            case .rows(let cols, let data):
                columns = cols
                rows = data
                showGrid = true
                statusMessage = "\(data.count) row(s)."
            case .change(let msg):
                statusMessage = msg
                session.lastExecutionSummary = msg
                session.refreshTables()
            }
        } catch {
            session.lastError = error.localizedDescription
            statusMessage = error.localizedDescription
        }
    }
}

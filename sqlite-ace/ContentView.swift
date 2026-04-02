//
//  ContentView.swift
//  sqlite-ace
//

import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var session = DatabaseSession()
    @State private var selectedTable: String?
    @State private var selectedTab: DetailTab = .browse
    @State private var showImporter = false

    private enum DetailTab: String, CaseIterable {
        case browse = "Data"
        case sql = "SQL"
    }

    private static let databaseContentTypes: [UTType] = {
        let exts = ["sqlite", "db", "sqlite3", "sqlitedb"]
        let fromExts = exts.compactMap { UTType(filenameExtension: $0) }
        return fromExts.isEmpty ? [.data] : fromExts
    }()

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 0) {
                if session.isOpen, let url = session.fileURL {
                    Label(url.lastPathComponent, systemImage: "cylinder.split.1x2")
                        .font(.headline)
                        .padding([.horizontal, .top])
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    HStack(alignment: .center, spacing: 10) {
                        BrandMarkView(size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("SQLite Ace")
                                .font(.headline)
                            Text("No database open")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding([.horizontal, .top])
                }

                List(session.tables, id: \.self, selection: $selectedTable) { name in
                    Label(name, systemImage: "tablecells")
                }
                .listStyle(.sidebar)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 260)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Open…", systemImage: "folder") {
                        showImporter = true
                    }
                    .help("Open SQLite database")
                }
                if session.isOpen {
                    ToolbarItem(placement: .automatic) {
                        Button("Close", systemImage: "xmark.circle") {
                            session.close()
                            selectedTable = nil
                        }
                    }
                }
            }
        } detail: {
            if session.isOpen {
                VStack(spacing: 0) {
                    Picker("", selection: $selectedTab) {
                        ForEach(DetailTab.allCases, id: \.self) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding()

                    Group {
                        switch selectedTab {
                        case .browse:
                            if let table = selectedTable {
                                TableDetailView(tableName: table, session: session)
                            } else {
                                emptyState(
                                    title: "Select a table",
                                    systemImage: "arrow.left",
                                    description: "Choose a table in the sidebar to preview rows."
                                )
                            }
                        case .sql:
                            QueryConsoleView(session: session)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                emptyState(
                    title: "SQLite Ace",
                    systemImage: "cylinder.split.1x2",
                    description: "Open a .sqlite or .db file to browse tables and run SQL.",
                    showBrandMark: true
                )
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Open Database…") { showImporter = true }
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: Self.databaseContentTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    session.open(url: url)
                    selectedTable = session.tables.first
                    selectedTab = .browse
                }
            case .failure(let err):
                session.lastError = err.localizedDescription
            }
        }
        .alert("Error", isPresented: Binding(
            get: { session.lastError != nil },
            set: { if !$0 { session.lastError = nil } }
        )) {
            Button("OK", role: .cancel) { session.lastError = nil }
        } message: {
            Text(session.lastError ?? "")
        }
    }

    @ViewBuilder
    private func emptyState(title: String, systemImage: String, description: String, showBrandMark: Bool = false) -> some View {
        VStack(spacing: 20) {
            if showBrandMark {
                BrandMarkView(size: 108)
            } else {
                Image(systemName: systemImage)
                    .font(.system(size: 48))
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(.title2)
                .fontWeight(.semibold)
            Text(description)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

#Preview {
    ContentView()
}

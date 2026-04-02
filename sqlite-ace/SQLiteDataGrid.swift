//
//  SQLiteDataGrid.swift
//  sqlite-ace
//

import AppKit
import SwiftUI

// MARK: - Copy (Sequel Ace–style tab-separated export of selection)

protocol SQLiteTableGridCopying: AnyObject {
    func tsvStringForCopy(includeHeaders: Bool) -> String?
}

final class SQLiteCopyTableView: NSTableView {
    weak var copySource: SQLiteTableGridCopying?

    /// Handles Edit ▸ Copy (and other `copy:` senders). Not written as `override` due to `NSCopying` naming clash on NSObject.
    @objc func copy(_ sender: Any?) {
        copySelectionToPasteboard()
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(copy(_:)) {
            return numberOfSelectedRows > 0
        }
        return super.validateUserInterfaceItem(item)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers == "c",
           numberOfSelectedRows > 0 {
            copySelectionToPasteboard()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private func copySelectionToPasteboard() {
        guard let text = copySource?.tsvStringForCopy(includeHeaders: true) else {
            NSSound.beep()
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        pb.setString(text, forType: .tabularText)
    }
}

// MARK: - SwiftUI wrapper

struct SQLiteDataGrid: NSViewRepresentable {
    var columns: [String]
    var rows: [[String]]
    /// When set, column headers are clickable and sync with SQL `ORDER BY`.
    var sortColumn: String?
    var sortAscending: Bool
    var onSort: ((String, Bool) -> Void)?
    /// Double-click a data cell (row index in current page, column index in `columns`).
    var onDoubleClick: ((_ row: Int, _ dataColumnIndex: Int) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onSort: onSort,
            onDoubleClick: onDoubleClick,
            sortColumn: sortColumn,
            sortAscending: sortAscending
        )
    }

    func makeNSView(context: Context) -> NSScrollView {
        let table = SQLiteCopyTableView()
        table.copySource = context.coordinator
        table.usesAlternatingRowBackgroundColors = true
        table.gridStyleMask = [.solidHorizontalGridLineMask, .solidVerticalGridLineMask]
        table.columnAutoresizingStyle = .sequentialColumnAutoresizingStyle
        table.rowSizeStyle = .small
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.style = .fullWidth
        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.doubleClick(_:))
        context.coordinator.tableView = table

        let scroll = NSScrollView()
        scroll.drawsBackground = true
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = table

        context.coordinator.update(
            columns: columns,
            rows: rows,
            sortColumn: sortColumn,
            sortAscending: sortAscending
        )
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.onSort = onSort
        context.coordinator.onDoubleClick = onDoubleClick
        context.coordinator.update(
            columns: columns,
            rows: rows,
            sortColumn: sortColumn,
            sortAscending: sortAscending
        )
    }

    final class Coordinator: NSObject, NSTableViewDelegate, NSTableViewDataSource, SQLiteTableGridCopying {
        static let rowNumID = NSUserInterfaceItemIdentifier("rownum")

        weak var tableView: NSTableView?
        var onSort: ((String, Bool) -> Void)?
        var onDoubleClick: ((_ row: Int, _ dataColumnIndex: Int) -> Void)?

        private(set) var columns: [String] = []
        private(set) var rows: [[String]] = []
        private var sortColumn: String?
        private var sortAscending: Bool

        init(
            onSort: ((String, Bool) -> Void)?,
            onDoubleClick: ((_ row: Int, _ dataColumnIndex: Int) -> Void)?,
            sortColumn: String?,
            sortAscending: Bool
        ) {
            self.onSort = onSort
            self.onDoubleClick = onDoubleClick
            self.sortColumn = sortColumn
            self.sortAscending = sortAscending
        }

        func update(columns newColumns: [String], rows newRows: [[String]], sortColumn: String?, sortAscending: Bool) {
            guard let table = tableView else { return }
            let schemaChanged = newColumns != columns
            let dataChanged = schemaChanged || newColumns != columns || newRows != rows
            self.sortColumn = sortColumn
            self.sortAscending = sortAscending
            columns = newColumns
            rows = newRows

            if schemaChanged {
                while table.tableColumns.count > 0 {
                    table.removeTableColumn(table.tableColumns[0])
                }
                let rowCol = NSTableColumn(identifier: Self.rowNumID)
                rowCol.title = "#"
                rowCol.minWidth = 36
                rowCol.width = 48
                rowCol.maxWidth = 72
                rowCol.resizingMask = [.userResizingMask, .autoresizingMask]
                rowCol.sortDescriptorPrototype = nil
                table.addTableColumn(rowCol)

                let sortable = onSort != nil
                for (i, name) in newColumns.enumerated() {
                    let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("col\(i)"))
                    col.title = name
                    col.minWidth = 64
                    let estimated = CGFloat(name.count) * 7 + 48
                    col.width = min(max(estimated, 100), 320)
                    col.maxWidth = 8000
                    col.resizingMask = [.userResizingMask, .autoresizingMask]
                    if sortable {
                        col.sortDescriptorPrototype = NSSortDescriptor(key: "col\(i)", ascending: true)
                    } else {
                        col.sortDescriptorPrototype = nil
                    }
                    table.addTableColumn(col)
                }
            }
            // SwiftUI can call updateNSView on every layout pass; reloading every time clears selection
            // and breaks the first double-click / cell interaction. Only reload when data or schema changes.
            if dataChanged {
                table.reloadData()
            }
            applySortDescriptors(to: table)
        }

        private func applySortDescriptors(to table: NSTableView) {
            guard onSort != nil else {
                table.sortDescriptors = []
                return
            }
            if let sc = sortColumn, let idx = columns.firstIndex(of: sc) {
                table.sortDescriptors = [NSSortDescriptor(key: "col\(idx)", ascending: sortAscending)]
            } else {
                table.sortDescriptors = []
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            rows.count
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard onSort != nil else { return }
            guard let d = tableView.sortDescriptors.first,
                  let key = d.key,
                  key.hasPrefix("col"),
                  let idx = Int(key.dropFirst(3)),
                  idx < columns.count
            else { return }
            onSort?(columns[idx], d.ascending)
        }

        @objc func doubleClick(_ sender: Any?) {
            guard let tv = sender as? NSTableView ?? tableView else { return }
            let r = tv.clickedRow
            let c = tv.clickedColumn
            guard r >= 0, c >= 0, c < tv.tableColumns.count else { return }
            let col = tv.tableColumns[c]
            if col.identifier == Self.rowNumID { return }
            let raw = col.identifier.rawValue
            guard raw.hasPrefix("col"), let idx = Int(raw.dropFirst(3)) else { return }
            onDoubleClick?(r, idx)
        }

        func tsvStringForCopy(includeHeaders: Bool) -> String? {
            guard let tv = tableView else { return nil }
            let selected = tv.selectedRowIndexes
            if selected.isEmpty { return nil }
            var lines: [String] = []
            if includeHeaders {
                lines.append(columns.map(Self.escapeTSVCell).joined(separator: "\t"))
            }
            for i in selected {
                guard i < rows.count else { continue }
                let row = rows[Int(i)]
                let cells = row.map(Self.escapeTSVCell).joined(separator: "\t")
                lines.append(cells)
            }
            return lines.joined(separator: "\n")
        }

        private static func escapeTSVCell(_ s: String) -> String {
            s
                .replacingOccurrences(of: "\t", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: "")
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn else { return nil }
            let identifier = tableColumn.identifier

            let cellView: NSTableCellView
            if let existing = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView {
                cellView = existing
            } else {
                let v = NSTableCellView()
                v.identifier = identifier
                let tf = NSTextField(labelWithString: "")
                tf.translatesAutoresizingMaskIntoConstraints = false
                tf.drawsBackground = false
                tf.isBordered = false
                tf.isEditable = false
                tf.isSelectable = true
                (tf.cell as? NSTextFieldCell)?.lineBreakMode = .byTruncatingTail
                tf.maximumNumberOfLines = 1
                tf.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                v.textField = tf
                v.addSubview(tf)
                NSLayoutConstraint.activate([
                    tf.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 8),
                    tf.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -8),
                    tf.centerYAnchor.constraint(equalTo: v.centerYAnchor),
                ])
                cellView = v
            }

            guard let tf = cellView.textField else { return cellView }

            if identifier == Self.rowNumID {
                tf.stringValue = String(row + 1)
                tf.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
                tf.textColor = .secondaryLabelColor
                tf.alignment = .right
                tf.toolTip = nil
            } else {
                let raw = identifier.rawValue
                let idx = raw.hasPrefix("col") ? Int(raw.dropFirst(3)) ?? 0 : 0
                let text: String
                if row < rows.count, idx < rows[row].count {
                    text = rows[row][idx]
                } else {
                    text = ""
                }
                tf.stringValue = text
                tf.font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize - 1, weight: .regular)
                tf.textColor = .labelColor
                tf.alignment = .natural
                tf.toolTip = text.count > 48 ? text : nil
            }

            return cellView
        }
    }
}

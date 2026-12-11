import AppKit
import FitCore
import SwiftUI

/// The Open Large CSV window: search and options on top, the table, and a status line.
struct LargeCSVView: View {
    @Bindable var viewer: LargeCSVViewer
    @State private var goTo = ""

    var body: some View {
        VStack(spacing: 0) {
            controls
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            status
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
        }
        .frame(minWidth: 560, minHeight: 320)
    }

    private var controls: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                TextField("Search", text: $viewer.query)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 160, maxWidth: 280)
                    .onSubmit { viewer.submit() }
                Button { viewer.find(backwards: true) } label: { Image(systemName: "chevron.up") }
                    .help("Previous match")
                Button { viewer.find() } label: { Image(systemName: "chevron.down") }
                    .help("Next match")
            }
            Toggle("Only matching rows", isOn: $viewer.onlyMatches)
                .toggleStyle(.checkbox)
            Spacer(minLength: 8)
            Toggle("First row is a header", isOn: $viewer.headerRow)
                .toggleStyle(.checkbox)
            TextField("Go to row", text: $goTo)
                .textFieldStyle(.roundedBorder)
                .frame(width: 90)
                .onSubmit {
                    if let n = Int(goTo.filter(\.isNumber)) { viewer.go(toRow: n) }
                }
        }
        .disabled(viewer.state != .ready)
    }

    @ViewBuilder private var content: some View {
        switch viewer.state {
        case .loading(let p):
            VStack(spacing: 10) {
                ProgressView(value: p)
                    .frame(width: 260)
                Text("Reading “\(viewer.url.lastPathComponent)”…")
                    .font(.headline)
                Text("Each row's place is noted once, so scrolling and search are quick afterwards.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
        case .failed(let text):
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 30))
                    .foregroundStyle(.secondary)
                Text(text)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
            .padding(24)
        case .ready:
            LargeCSVTable(viewer: viewer, generation: viewer.generation, scroll: viewer.scrollRequest)
        }
    }

    private var status: some View {
        HStack(spacing: 8) {
            Text(viewer.statusText)
                .lineLimit(1)
            if viewer.isSearching {
                ProgressView().controlSize(.small)
            }
            Spacer()
            if let message = viewer.message {
                Text(message)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .frame(minHeight: 18)
    }
}

/// An `NSTableView` that asks the viewer for the rows it shows, so only those are ever read.
struct LargeCSVTable: NSViewRepresentable {
    let viewer: LargeCSVViewer
    let generation: Int
    let scroll: LargeCSVViewer.ScrollRequest?

    func makeCoordinator() -> Coordinator { Coordinator(viewer: viewer) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = LargeCSVTableView()
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = true
        table.allowsColumnReordering = false
        table.allowsColumnResizing = true
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.style = .plain
        table.rowHeight = 20
        table.intercellSpacing = NSSize(width: 6, height: 2)
        table.gridStyleMask = [.solidVerticalGridLineMask]
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        let coordinator = context.coordinator
        table.onCopy = { [weak coordinator] in coordinator?.copySelection() }
        let menu = NSMenu()
        menu.addItem(withTitle: "Copy Rows", action: #selector(LargeCSVTableView.copy(_:)), keyEquivalent: "")
        table.menu = menu

        let scrollView = NSScrollView()
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        coordinator.table = table
        coordinator.generation = generation
        coordinator.rebuild()
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        let c = context.coordinator
        if c.generation != generation {
            c.generation = generation
            c.rebuild()
        }
        if let scroll, scroll != c.lastScroll {
            c.lastScroll = scroll
            c.reveal(scroll.row)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        let viewer: LargeCSVViewer
        weak var table: NSTableView?
        var generation = -1
        var lastScroll: LargeCSVViewer.ScrollRequest?
        private var cached: (row: Int, cells: [String])?
        private static let numberID = NSUserInterfaceItemIdentifier("number")
        private static let cellID = NSUserInterfaceItemIdentifier("cell")

        init(viewer: LargeCSVViewer) {
            self.viewer = viewer
        }

        func rebuild() {
            guard let table else { return }
            cached = nil
            for column in table.tableColumns { table.removeTableColumn(column) }
            let number = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("#"))
            number.title = "#"
            number.width = max(44, CGFloat(String(viewer.rowCount).count) * 8 + 16)
            number.minWidth = 36
            table.addTableColumn(number)
            for i in 0..<viewer.columnCount {
                let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("c\(i)"))
                column.title = viewer.columnTitle(i)
                column.headerToolTip = column.title
                column.width = 150
                column.minWidth = 40
                table.addTableColumn(column)
            }
            table.reloadData()
        }

        func reveal(_ row: Int) {
            guard let table, row >= 0, row < table.numberOfRows else { return }
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
        }

        func copySelection() {
            guard let table else { return }
            viewer.copy(displayRows: Array(table.selectedRowIndexes))
        }

        func numberOfRows(in tableView: NSTableView) -> Int { viewer.displayCount }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn else { return nil }
            let key = tableColumn.identifier.rawValue
            let isNumber = key == "#"
            let id = isNumber ? Self.numberID : Self.cellID
            let field: NSTextField
            if let reused = tableView.makeView(withIdentifier: id, owner: nil) as? NSTextField {
                field = reused
            } else {
                field = NSTextField(labelWithString: "")
                field.identifier = id
                field.lineBreakMode = .byTruncatingTail
                field.cell?.truncatesLastVisibleLine = true
                if isNumber {
                    field.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
                    field.textColor = .secondaryLabelColor
                    field.alignment = .right
                } else {
                    field.font = .systemFont(ofSize: NSFont.systemFontSize)
                }
            }
            if isNumber {
                field.stringValue = viewer.rowNumber(row).formatted()
            } else {
                let i = Int(key.dropFirst()) ?? 0
                let cells = cellsFor(row)
                field.stringValue = i < cells.count ? Self.shown(cells[i]) : ""
            }
            return field
        }

        private func cellsFor(_ row: Int) -> [String] {
            if let cached, cached.row == row { return cached.cells }
            let cells = viewer.cells(row)
            cached = (row, cells)
            return cells
        }

        /// A value on one line, cut short if it's very long.
        static func shown(_ value: String) -> String {
            var s = value.count > 400 ? String(value.prefix(400)) + "…" : value
            if s.contains(where: { $0.isNewline }) {
                s = s.split(whereSeparator: \.isNewline).joined(separator: " ↵ ")
            }
            return s
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard let table else { return }
            viewer.selectedDisplayRow = table.selectedRow >= 0 ? table.selectedRow : nil
        }
    }
}

/// Lets ⌘C and the context menu copy the selected rows.
final class LargeCSVTableView: NSTableView {
    var onCopy: (() -> Void)?

    @objc func copy(_ sender: Any?) {
        onCopy?()
    }
}

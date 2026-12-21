/*
 * Bittorrent Client using Qt and libtorrent.
 * Copyright (C) 2026  svbmwjwj <255624542+svbmwjwj@users.noreply.github.com>
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301, USA.
 *
 * In addition, as a special exception, the copyright holders give permission to
 * link this program with the OpenSSL project's "OpenSSL" library (or with
 * modified versions of it that use the same license as the "OpenSSL" library),
 * and distribute the linked executables. You must obey the GNU General Public
 * License in all respects for all of the code used other than "OpenSSL".  If you
 * modify file(s), you may extend this exception to your version of the file(s),
 * but you are not obligated to do so. If you do not wish to do so, delete this
 * exception statement from your version.
 */

import AppKit
import SwiftUI

// SwiftUI's Table has no API for sizing a column to its content, so this file
// reaches the NSTableView that backs a Table and sizes its columns through
// AppKit. It relies on how SwiftUI builds a Table today (an NSTableView in an
// NSScrollView, with each cell's content in an NSHostingView). When that
// changes, the table is not found or its cells are not measured, and the
// commands do nothing.

extension View {
    /// Lets the user size the columns of the Table this modifies to their content,
    /// as Qt's "Resize to contents" does: "Size All Columns to Fit" in the
    /// header's context menu, and double-clicking a column divider.
    /// A Table with column customization keeps the new widths with the others.
    /// "Size All Columns to Fit" spreads the columns over the table's width, by
    /// their content, as does each change of `fitRequest`.
    ///
    /// With `fixedRowHeights`, every row is as high as the first one shown.
    /// SwiftUI sizes each row to its content, and AppKit then measures every
    /// row added to a table that shows only a few: going from one row to 1000
    /// takes about a minute. For tables whose rows are all as high as each
    /// other.
    ///
    /// With `keepsSelectedRowVisible`, the table scrolls its first selected
    /// row back into sight when it gets shorter, as when something opens over
    /// its bottom edge in a safe area inset.
    func columnsSizeToFit(fitRequest: Int = 0, fixedRowHeights: Bool = false, keepsSelectedRowVisible: Bool = false) -> some View {
        modifier(ColumnFitting(fitRequest: fitRequest, fixedRowHeights: fixedRowHeights,
                               keepsSelectedRowVisible: keepsSelectedRowVisible))
    }
}

private struct ColumnFitting: ViewModifier {
    let fitRequest: Int
    let fixedRowHeights: Bool
    let keepsSelectedRowVisible: Bool
    /// The rows' height, once measured.
    @State private var rowHeight: CGFloat?
    @Environment(\.defaultMinListRowHeight) private var minRowHeight

    func body(content: Content) -> some View {
        if fixedRowHeights {
            // SwiftUI sets the table's rowHeight from this, now and then.
            content
                .environment(\.defaultMinListRowHeight, max(rowHeight ?? 0, minRowHeight))
                .background(TableAnchor(fitRequest: fitRequest, keepsSelectedRowVisible: keepsSelectedRowVisible) { rowHeight = $0 })
        } else {
            content.background(TableAnchor(fitRequest: fitRequest, keepsSelectedRowVisible: keepsSelectedRowVisible, onRowHeight: nil))
        }
    }
}

/// Sits behind a Table, with the same frame, to tell which NSTableView backs it.
private struct TableAnchor: NSViewRepresentable {
    let fitRequest: Int
    let keepsSelectedRowVisible: Bool
    /// Called with the rows' height once their heights are fixed; nil to
    /// leave them to SwiftUI.
    let onRowHeight: ((CGFloat) -> Void)?

    func makeNSView(context: Context) -> TableAnchorView {
        let view = TableAnchorView()
        view.fitRequest = fitRequest
        view.keepsSelectedRowVisible = keepsSelectedRowVisible
        return view
    }

    func updateNSView(_ view: TableAnchorView, context: Context) {
        if let onRowHeight {
            view.onRowHeight = onRowHeight
            // After this update, so that the table exists.
            DispatchQueue.main.async { [weak view] in
                view?.fixRowHeights()
            }
        }
        guard view.fitRequest != fitRequest else { return }
        view.fitRequest = fitRequest
        // After this update, so that the table has its rows.
        DispatchQueue.main.async { [weak view] in
            if let table = view?.table {
                ColumnFitter.shared.sizeAllToFit(table)
            }
        }
    }
}

private final class TableAnchorView: NSView {
    var fitRequest = 0
    var keepsSelectedRowVisible = false
    private weak var cachedTable: NSTableView?
    private var tableFrameObserver: NSObjectProtocol?

    var onRowHeight: ((CGFloat) -> Void)?

    /// Gives every row of the table the height of the cells of a row shown,
    /// once the table shows one, and tells onRowHeight. Until then, and in
    /// case SwiftUI turns automatic heights back on, looks again each time
    /// the table's size changes.
    func fixRowHeights() {
        guard let table, table.usesAutomaticRowHeights else { return }
        // The cells' own heights: the row's and rowHeight are SwiftUI's
        // estimate until AppKit has measured the row.
        let row = table.rows(in: table.visibleRect).location
        let heights = row >= table.numberOfRows ? [] : (0..<table.numberOfColumns).compactMap { column in
            table.view(atColumn: column, row: row, makeIfNecessary: false)?.fittingSize.height
        }
        if let height = heights.max(), height > 0 {
            table.usesAutomaticRowHeights = false
            table.rowHeight = height
            onRowHeight?(height)
        }
        guard tableFrameObserver == nil else { return }
        tableFrameObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: table, queue: .main
        ) { [weak self] _ in
            // After the update that changed the rows.
            DispatchQueue.main.async { [weak self] in
                self?.fixRowHeights()
            }
        }
    }

    private func stopObservingTable() {
        if let tableFrameObserver {
            NotificationCenter.default.removeObserver(tableFrameObserver)
        }
        tableFrameObserver = nil
    }

    /// This view has the frame the Table takes up, which shrinks with the
    /// safe area inset over its bottom edge.
    override func setFrameSize(_ newSize: NSSize) {
        let isShrinking = newSize.height < frame.height
        super.setFrameSize(newSize)
        guard keepsSelectedRowVisible, isShrinking else { return }
        // After the scroll view has its new content insets.
        DispatchQueue.main.async { [weak self] in
            guard let table = self?.table, table.selectedRow >= 0 else { return }
            table.scrollRowToVisible(table.selectedRow)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            ColumnFitter.shared.add(self)
        } else {
            stopObservingTable()
        }
    }

    /// The table whose scroll view covers most of this view's frame.
    var table: NSTableView? {
        guard let window, let contentView = window.contentView else { return nil }
        let frame = convert(bounds, to: nil)
        if let table = cachedTable, table.window === window, overlap(of: table, with: frame) > 0.9 {
            return table
        }
        var best: (table: NSTableView, overlap: CGFloat)?
        forEachTable(in: contentView) { table in
            let overlap = overlap(of: table, with: frame)
            if overlap > (best?.overlap ?? 0.9) {
                best = (table, overlap)
            }
        }
        cachedTable = best?.table
        return cachedTable
    }

    /// The share of the larger of the two areas that both cover.
    private func overlap(of table: NSTableView, with frame: NSRect) -> CGFloat {
        guard let scrollView = table.enclosingScrollView, !table.isHiddenOrHasHiddenAncestor else { return 0 }
        let tableFrame = scrollView.convert(contentArea(of: scrollView), to: nil)
        let common = tableFrame.intersection(frame)
        let largest = max(tableFrame.width * tableFrame.height, frame.width * frame.height)
        guard !common.isNull, largest > 0 else { return 0 }
        return common.width * common.height / largest
    }

    private func forEachTable(in view: NSView, _ body: (NSTableView) -> Void) {
        if let table = view as? NSTableView {
            body(table)
            return
        }
        for subview in view.subviews {
            forEachTable(in: subview, body)
        }
    }
}

/// Watches the mouse for the header clicks of the tables that opted in.
@MainActor
private final class ColumnFitter {
    static let shared = ColumnFitter()

    /// How many cells beyond the visible rows one command measures, from the top:
    /// Qt's default of 1000 rows for one column, fewer rows per column for many,
    /// since measuring a cell that is not shown takes about half a millisecond.
    private static let cellLimit = 1000
    /// How close to a divider a double-click sizes the column on its left.
    private static let dividerSlop: CGFloat = 4

    private var anchors: [WeakAnchor] = []
    private var monitor: Any?

    func add(_ anchor: TableAnchorView) {
        anchors.removeAll { $0.view == nil || $0.view === anchor }
        anchors.append(WeakAnchor(view: anchor))
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            let handled = MainActor.assumeIsolated { ColumnFitter.shared.handle(event) }
            return handled ? nil : event
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        let isMenuClick = event.type == .rightMouseDown
            || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
        let isDoubleClick = event.type == .leftMouseDown && event.clickCount == 2
        guard isMenuClick || isDoubleClick, let window = event.window else { return false }

        for anchor in anchors {
            guard let view = anchor.view, view.window === window, let table = view.table,
                  let header = table.headerView else { continue }
            let point = header.convert(event.locationInWindow, from: nil)
            guard header.visibleRect.contains(point) else { continue }
            if isMenuClick {
                showMenu(for: event, in: header, table: table)
                return true
            }
            guard let column = dividerColumn(at: point, in: header, table: table) else { return false }
            sizeToFit(table, columns: [column])
            return true
        }
        return false
    }

    /// The column whose right edge is at `point`, if it can be resized.
    private func dividerColumn(at point: NSPoint, in header: NSTableHeaderView, table: NSTableView) -> Int? {
        let columns = table.columnIndexes(in: header.visibleRect)
        return columns.first { column in
            abs(header.headerRect(ofColumn: column).maxX - point.x) <= Self.dividerSlop
                && isResizable(table.tableColumns[column])
        }
    }

    /// Shows the menu that SwiftUI gives the header, if any, with the sizing command first.
    private func showMenu(for event: NSEvent, in header: NSTableHeaderView, table: NSTableView) {
        let menu = header.menu(for: event) ?? NSMenu()
        if !menu.items.isEmpty {
            menu.insertItem(.separator(), at: 0)
        }
        menu.insertItem(MenuAction(String(localized: "Size All Columns to Fit")) { [weak table] in
            if let table { self.sizeAllToFit(table) }
        }, at: 0)
        NSMenu.popUpContextMenu(menu, with: event, for: header)
    }

    private func isResizable(_ column: NSTableColumn) -> Bool {
        !column.isHidden && column.resizingMask.contains(.userResizingMask) && column.maxWidth > column.minWidth
    }

    /// Sizes the columns to their content, then spreads them over the table's
    /// width: room left over goes to every column by its width, and when the
    /// content is wider than the table, the widest columns are cut to one width
    /// so that the narrow ones keep theirs.
    func sizeAllToFit(_ table: NSTableView) {
        let columns = table.tableColumns.indices.filter { isResizable(table.tableColumns[$0]) }
        let rows = measuredRows(of: table, columnCount: columns.count)
        let ideal = columns.map { column in
            let tableColumn = table.tableColumns[column]
            let width = idealWidth(of: table, column: column, rows: rows)
            return min(max(width, tableColumn.minWidth), tableColumn.maxWidth)
        }
        let shown = table.tableColumns.filter { !$0.isHidden }
        let fixed = shown.reduce(CGFloat(0)) { $0 + (isResizable($1) ? 0 : $1.width) }
        let spacing = table.intercellSpacing.width * CGFloat(shown.count)
        let width = table.enclosingScrollView.map { contentArea(of: $0).width } ?? table.bounds.width
        let widths = spread(ideal, over: width - fixed - spacing - horizontalPadding(of: table))
        for (column, width) in zip(columns, widths) {
            let tableColumn = table.tableColumns[column]
            tableColumn.width = min(max(width.rounded(.down), tableColumn.minWidth), tableColumn.maxWidth)
        }
    }

    /// The room the table leaves beside its columns: the inset style pads
    /// its rows on both sides, as much as before the first column. Without
    /// it, the columns would push the table past the scroll view's edge, and
    /// the last one's content against it. Not the table's width less the
    /// columns', which also counts room the columns do not fill yet.
    private func horizontalPadding(of table: NSTableView) -> CGFloat {
        guard let first = table.tableColumns.indices.first(where: { !table.tableColumns[$0].isHidden }) else { return 0 }
        return 2 * table.rect(ofColumn: first).minX
    }

    private func sizeToFit(_ table: NSTableView, columns: [Int]) {
        let rows = measuredRows(of: table, columnCount: columns.count)
        for column in columns where isResizable(table.tableColumns[column]) {
            let tableColumn = table.tableColumns[column]
            let width = idealWidth(of: table, column: column, rows: rows)
            tableColumn.width = min(max(width, tableColumn.minWidth), tableColumn.maxWidth)
        }
    }

    /// The visible rows and the first ones, as many as `cellLimit` allows.
    private func measuredRows(of table: NSTableView, columnCount: Int) -> Set<Int> {
        let visible = table.rows(in: table.visibleRect)
        let rowLimit = max(100, Self.cellLimit / max(1, columnCount))
        return Set(visible.lowerBound..<visible.upperBound)
            .union(0..<min(table.numberOfRows, rowLimit))
    }

    /// The width of the column's widest cell among `rows`, or of its header.
    private func idealWidth(of table: NSTableView, column: Int, rows: Set<Int>) -> CGFloat {
        var width = headerWidth(of: table.tableColumns[column], in: table)
        for row in rows {
            if let cellWidth = contentWidth(of: table, column: column, row: row) {
                width = max(width, cellWidth)
            }
        }
        return width.rounded(.up)
    }

    /// Widths that add up to `room`, from the columns' ideal widths.
    private func spread(_ ideal: [CGFloat], over room: CGFloat) -> [CGFloat] {
        let total = ideal.reduce(0, +)
        guard total > 0, room > 0 else { return ideal }
        if total <= room {
            return ideal.map { $0 * room / total }
        }
        // The narrowest columns keep their width while it is below an equal
        // share of the room the others leave; the rest get that share.
        var left = room
        var count = CGFloat(ideal.count)
        var cap = room / count
        for width in ideal.sorted() {
            cap = left / count
            guard width <= cap else { break }
            left -= width
            count -= 1
        }
        return ideal.map { min($0, cap) }
    }

    private func headerWidth(of column: NSTableColumn, in table: NSTableView) -> CGFloat {
        // Not the cell's own size, which leaves room for the sort indicator only
        // on the column that is sorted now.
        let cell = column.headerCell
        var width = cell.attributedStringValue.size().width + 8
        if column.sortDescriptorPrototype != nil {
            let bounds = NSRect(x: 0, y: 0, width: 100, height: table.headerView?.frame.height ?? 24)
            width += cell.sortIndicatorRect(forBounds: bounds).width + 6
        }
        return width
    }

    /// The width the cell's content asks for. The hosting view spans the whole
    /// column, and a cell's content already holds its padding.
    private func contentWidth(of table: NSTableView, column: Int, row: Int) -> CGFloat? {
        // Making a cell can let SwiftUI apply pending changes to the rows,
        // and AppKit raises for a row past the end.
        guard row < table.numberOfRows, column < table.numberOfColumns,
              let cell = table.view(atColumn: column, row: row, makeIfNecessary: true),
              let host = cell.subviews.first as? SizableHostingView else { return nil }
        let options = host.sizingOptions
        host.sizingOptions = options.union(.intrinsicContentSize)
        let ideal = host.intrinsicContentSize.width
        host.sizingOptions = options
        return ideal > 0 ? ideal + 1 : nil
    }
}

private struct WeakAnchor {
    weak var view: TableAnchorView?
}

/// Every NSHostingView, whatever its content, so a cell's ideal width can be read.
@MainActor
private protocol SizableHostingView: NSView {
    var sizingOptions: NSHostingSizingOptions { get set }
}

extension NSHostingView: SizableHostingView {}

private final class MenuAction: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func run() {
        handler()
    }
}

/// The scroll view's bounds without its content insets. Since macOS 26 a
/// table's scroll view reaches under the sidebar and the toolbar, and the
/// insets mark the part the Table takes up.
@MainActor
private func contentArea(of scrollView: NSScrollView) -> NSRect {
    let insets = scrollView.contentInsets
    var area = scrollView.bounds
    area.origin.x += insets.left
    area.size.width -= insets.left + insets.right
    area.origin.y += scrollView.isFlipped ? insets.top : insets.bottom
    area.size.height -= insets.top + insets.bottom
    return area.width > 0 && area.height > 0 ? area : scrollView.bounds
}

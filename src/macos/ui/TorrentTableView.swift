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

import SwiftUI

typealias TorrentSort = KeyPathComparator<TorrentItem>

struct TorrentTableView: View {
    @Environment(SessionModel.self) var model
    // Remembers which columns are shown, and their order and widths.
    @AppStorage("TransferList/Columns") private var columns = TableColumnCustomization<TorrentItem>()
    /// The columns are sized to fit once by themselves; after that the widths are the user's.
    @AppStorage("TransferList/ColumnsFitted") private var hasFittedColumns = false
    @State private var queueDrop = QueueDropTarget()

    var body: some View {
        @Bindable var model = model
        let rows = model.visibleTorrents.sorted(using: model.sortOrder)
        let reorderable = isQueueOrder(model.sortOrder)
        let _ = queueDrop.update(rows: rows, isReorderable: reorderable)

        Table(of: TorrentItem.self, selection: $model.selection, sortOrder: $model.sortOrder, columnCustomization: $columns) {
            mainColumns
            transferColumns
            detailColumns
        } rows: {
            queueRows(rows, drop: queueDrop)
        }
        .environment(\.isQueueReorderable, reorderable)
        .columnsSizeToFit(fitRequest: model.columnFitRequest, fixedRowHeights: true, keepsSelectedRowVisible: true)
        .task(id: rows.count) {
            mergeSpeedColumns()
            guard !rows.isEmpty, !hasFittedColumns else { return }
            // Once the rows stop changing: measuring cells makes views for
            // rows not shown, and a crash in AppKit seen once while many
            // torrents were being added came from there. This also waits
            // for the table to lay out its columns after it first appears.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            model.columnFitRequest += 1
            hasFittedColumns = true
        }
        .onKeyPress(.space) {
            model.toggleQuickLook(rows.filter { model.selection.contains($0.id) })
            return .handled
        }
        .onChange(of: model.selection) {
            QuickLookPreview.shared.selectionChanged(.torrents, urls: model.quickLookURLs(rows.filter { model.selection.contains($0.id) }))
        }
        .onDeleteCommand {
            model.requestRemoval(model.torrents(model.selection))
        }
        .contextMenu(forSelectionType: TorrentItem.ID.self) { ids in
            TorrentMenu(ids: ids)
        } primaryAction: { ids in
            model.open(ids)
        }
        .overlay {
            if rows.isEmpty {
                EmptyTableView(hasTorrents: !model.torrents.isEmpty, isBTMode: model.isBTMode)
            }
        }
    }
}

extension TorrentTableView {
    /// Once: the Speed column took the place of Down Speed and Up Speed,
    /// keeping Down Speed's ID. It is shown if either was, and the columns
    /// are sized to fit again, since it is wider.
    private func mergeSpeedColumns() {
        let key = "TransferList/SpeedColumnsMerged"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        if columns[visibility: "uploadSpeed"] == .visible {
            columns[visibility: "downloadSpeed"] = .visible
        }
        hasFittedColumns = false
    }
}

extension EnvironmentValues {
    /// Whether queued rows are dragged to reorder the queue.
    @Entry var isQueueReorderable = false
}

private struct EmptyTableView: View {
    let hasTorrents: Bool
    let isBTMode: Bool

    var body: some View {
        ContentUnavailableView {
            Label(hasTorrents ? "No Matching Torrents" : "No Torrents", systemImage: "tray")
        } description: {
            if !hasTorrents {
                Text(isBTMode ? "Drop .torrent files here, or add a magnet link." : "Drop .torrent files here, or add their URLs.")
            }
        }
    }
}

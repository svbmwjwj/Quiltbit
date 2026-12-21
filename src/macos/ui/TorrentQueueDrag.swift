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

import QBTBridge
import SwiftUI
import UniformTypeIdentifiers

/// Reordering the download queue by dragging rows. Only while the queue is
/// on and the list is sorted by "#" ascending, and only torrents with a
/// queue position: elsewhere the rows' order says nothing about the queue.
extension TorrentTableView {
    /// The rows, draggable and accepting drops between them while the queue can be reordered.
    @TableRowBuilder<TorrentItem>
    func queueRows(_ rows: [TorrentItem], drop: QueueDropTarget) -> some TableRowContent<TorrentItem> {
        ForEach(rows) { torrent in
            TableRow(torrent)
                .itemProvider(drop.isReorderable && torrent.queuePosition >= 0 ? { Self.itemProvider(torrent.id) } : nil)
        }
        // Always accepts the type: the table takes it in once, and keeps
        // this action as first given. Only rows dragged while the queue can
        // be reordered carry it.
        .onInsert(of: [.quiltbitQueuedTorrent]) { index, providers in
            guard drop.isReorderable else { return }
            let rows = drop.rows
            Task { @MainActor in
                let ids = await Self.torrentIDs(providers)
                model.moveInQueue(Set(ids), toRow: index, of: rows)
            }
        }
    }

    /// Whether the list is in queue order, so that rows can be dropped between others.
    func isQueueOrder(_ sortOrder: [TorrentSort]) -> Bool {
        guard model.isQueueingEnabled, let first = sortOrder.first else { return false }
        return first.keyPath == \TorrentItem.queueOrder && first.order == .forward
    }

    /// Plain text too, so that the rows can still be dropped on a category or tag.
    private static func itemProvider(_ id: TorrentItem.ID) -> NSItemProvider {
        let provider = NSItemProvider(item: Data(id.utf8) as NSData, typeIdentifier: UTType.quiltbitQueuedTorrent.identifier)
        provider.registerObject(id as NSString, visibility: .all)
        return provider
    }

    private static func torrentIDs(_ providers: [NSItemProvider]) async -> [TorrentItem.ID] {
        var ids: [TorrentItem.ID] = []
        for provider in providers {
            let data = await withCheckedContinuation { continuation in
                _ = provider.loadDataRepresentation(for: .quiltbitQueuedTorrent) { data, _ in
                    continuation.resume(returning: data)
                }
            }
            if let data, let id = String(data: data, encoding: .utf8) {
                ids.append(id)
            }
        }
        return ids
    }
}

/// The table as it is now, for the drop action, which the table keeps
/// from its first update.
final class QueueDropTarget {
    private(set) var rows: [TorrentItem] = []
    private(set) var isReorderable = false

    func update(rows: [TorrentItem], isReorderable: Bool) {
        self.rows = rows
        self.isReorderable = isReorderable
    }
}

extension SessionModel {
    /// Moves the queued torrents among `ids` before the row at `index` of
    /// the list in queue order, keeping their order. Rows of torrents that
    /// are not queued, or are being moved, do not count as places to drop.
    func moveInQueue(_ ids: Set<TorrentItem.ID>, toRow index: Int, of rows: [TorrentItem]) {
        let queue = torrents.filter { $0.queuePosition >= 0 }.sorted { $0.queuePosition < $1.queuePosition }
        let moved = queue.filter { ids.contains($0.id) }.map(\.id)
        let others = queue.filter { !ids.contains($0.id) }.map(\.id)
        guard !moved.isEmpty else { return }

        let isPlace = { (row: TorrentItem) in row.queuePosition >= 0 && !ids.contains(row.id) }
        let insertion: Int
        if let next = rows[index...].first(where: isPlace), let place = others.firstIndex(of: next.id) {
            insertion = place
        } else if let previous = rows[..<index].last(where: isPlace), let place = others.firstIndex(of: previous.id) {
            insertion = place + 1
        } else {
            return
        }

        // The core moves torrents only to an end of the queue, keeping
        // their order: the moved ones go there, then the shorter side
        // goes past them.
        let before = Array(others[..<insertion])
        let after = Array(others[insertion...])
        if before.count <= after.count {
            QBTTorrentOptions.moveTorrents(toQueueTop: moved)
            QBTTorrentOptions.moveTorrents(toQueueTop: before)
        } else {
            QBTTorrentOptions.moveTorrents(toQueueBottom: moved)
            QBTTorrentOptions.moveTorrents(toQueueBottom: after)
        }
        refresh()
    }
}

extension UTType {
    /// A queued torrent's ID, dragged within the transfer list.
    static let quiltbitQueuedTorrent = UTType(exportedAs: "io.github.svbmwjwj.quiltbit.queued-torrent")
}

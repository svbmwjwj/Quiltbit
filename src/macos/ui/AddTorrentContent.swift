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

import Observation
import QBTBridge

/// The torrent's files and the priority the user chose for each of them.
@MainActor
@Observable
final class TorrentContent {
    private(set) var roots: [TorrentFileNode] = []
    var priorities: [QBTDownloadPriority]
    let sizes: [Int64]
    /// Each file's lowercased extension, by index.
    private(set) var fileExtensions: [String] = []

    init(sizes: [Int64], priorities: [QBTDownloadPriority], paths: [String]) {
        self.sizes = sizes
        self.priorities = priorities
        layOut(paths)
    }

    var totalSize: Int64 { sizes.reduce(0, +) }

    var wantedSize: Int64 {
        zip(sizes, priorities).reduce(0) { $0 + ($1.1 == .ignored ? 0 : $1.0) }
    }

    var wantedCount: Int { priorities.count { $0 != .ignored } }

    /// Builds the tree again, for paths in a new content layout.
    func layOut(_ paths: [String]) {
        fileExtensions = paths.map(FileKind.fileExtension(of:))
        roots = FileTree.nodes(paths: paths, sizes: sizes)
    }

    /// The nodes whose name contains `text` and whose files pass `type`,
    /// with the folders leading to them.
    func filtered(_ text: String, type: FileTypeFilter = .all) -> [TorrentFileNode] {
        FileTree.filtered(roots, text, type: type, fileExtensions: fileExtensions)
    }

    // MARK: Priorities

    /// The priority all files of the node share, or nil if they differ.
    func priority(of node: TorrentFileNode) -> QBTDownloadPriority? {
        guard let first = node.fileIndexes.first else { return nil }
        let value = priorities[first]
        return node.fileIndexes.allSatisfy { priorities[$0] == value } ? value : nil
    }

    func setPriority(_ priority: QBTDownloadPriority, of node: TorrentFileNode) {
        for index in node.fileIndexes { priorities[index] = priority }
    }

    /// Whether the file is downloaded. Checking a file gives it the normal
    /// priority; unchecking it, "do not download".
    func isWanted(_ index: Int) -> Bool { priorities[index] != .ignored }

    func setWanted(_ wanted: Bool, _ index: Int) {
        if wanted {
            if priorities[index] == .ignored { priorities[index] = .normal }
        } else {
            priorities[index] = .ignored
        }
    }

    func setAllWanted(_ wanted: Bool) {
        for index in priorities.indices { setWanted(wanted, index) }
    }

    /// Downloads the given files, keeping their priority if they have one,
    /// and skips all others.
    func setOnlyWanted(_ indexes: Set<Int>) {
        var updated = priorities
        for index in updated.indices {
            if !indexes.contains(index) {
                updated[index] = .ignored
            } else if updated[index] == .ignored {
                updated[index] = .normal
            }
        }
        priorities = updated
    }

    func setSkipped(_ indexes: some Sequence<Int>) {
        var updated = priorities
        for index in indexes { updated[index] = .ignored }
        priorities = updated
    }
}

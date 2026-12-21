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

/// A file or folder in a torrent's folder tree, shared by the "Add Torrent"
/// dialog and the details panel's Files tab.
final class TorrentFileNode: Identifiable {
    /// The path, unique in the torrent.
    let id: String
    let name: String
    /// The files at or below this node, as indexes into the torrent's files.
    let fileIndexes: [Int]
    let size: Int64
    /// Nil for a file.
    let children: [TorrentFileNode]?

    init(id: String, name: String, fileIndexes: [Int], size: Int64, children: [TorrentFileNode]?) {
        self.id = id
        self.name = name
        self.fileIndexes = fileIndexes
        self.size = size
        self.children = children
    }

    var isFolder: Bool { children != nil }
}

enum FileTree {
    /// The tree of the given file paths, folders first, then by name.
    static func nodes(paths: [String], sizes: [Int64]) -> [TorrentFileNode] {
        makeNodes(paths.enumerated().map { (index: $0.offset, components: $0.element.split(separator: "/").map(String.init)) },
                  depth: 0, parent: "", sizes: sizes)
    }

    private static func makeNodes(_ files: [(index: Int, components: [String])], depth: Int, parent: String, sizes: [Int64]) -> [TorrentFileNode] {
        var order: [String] = []
        var groups: [String: [(index: Int, components: [String])]] = [:]
        for file in files where file.components.count > depth {
            let name = file.components[depth]
            if groups[name] == nil { order.append(name) }
            groups[name, default: []].append(file)
        }

        let nodes = order.map { name -> TorrentFileNode in
            let members = groups[name] ?? []
            let path = parent.isEmpty ? name : parent + "/" + name
            let indexes = members.map(\.index)
            let size = indexes.reduce(Int64(0)) { $0 + sizes[$1] }
            if members.count == 1, members[0].components.count == depth + 1 {
                return TorrentFileNode(id: path, name: name, fileIndexes: indexes, size: size, children: nil)
            }
            let children = makeNodes(members, depth: depth + 1, parent: path, sizes: sizes)
            return TorrentFileNode(id: path, name: name, fileIndexes: indexes, size: size, children: children)
        }
        // Folders first, then by name, as Finder lists them.
        return nodes.sorted { lhs, rhs in
            if lhs.isFolder != rhs.isFolder { return lhs.isFolder }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// The nodes whose name contains `text` and whose files pass `type`,
    /// with the folders leading to them. `fileExtensions` holds each file's
    /// lowercased extension, by index.
    static func filtered(_ nodes: [TorrentFileNode], _ text: String, type: FileTypeFilter,
                         fileExtensions: [String]) -> [TorrentFileNode] {
        guard !text.isEmpty || type != .all else { return nodes }
        return filter(nodes, text, type, fileExtensions)
    }

    private static func filter(_ nodes: [TorrentFileNode], _ text: String, _ type: FileTypeFilter,
                               _ fileExtensions: [String]) -> [TorrentFileNode] {
        nodes.compactMap { node in
            let nameMatches = text.isEmpty || node.name.localizedCaseInsensitiveContains(text)
            guard let children = node.children else {
                let typeMatches = node.fileIndexes.allSatisfy { type.matches(fileExtensions[$0]) }
                return nameMatches && typeMatches ? node : nil
            }
            if nameMatches && type == .all { return node }
            let kept = filter(children, nameMatches ? "" : text, type, fileExtensions)
            guard !kept.isEmpty else { return nil }
            let indexes = kept.flatMap(\.fileIndexes)
            return TorrentFileNode(id: node.id, name: node.name, fileIndexes: indexes,
                                   size: kept.reduce(0) { $0 + $1.size }, children: kept)
        }
    }
}

/// A file or folder as a row of the Files tab's folder tree. A folder's
/// values sum up the files below it. A value, so that rows that did not
/// change compare equal and SwiftUI leaves them alone.
struct FileTreeRow: Identifiable, Equatable {
    /// Whether the files of a row are downloaded: all, some or none.
    enum Wanted {
        case none, some, all
    }

    /// The path, unique in the torrent.
    let id: String
    let name: String
    let depth: Int
    let isFolder: Bool
    let isExpanded: Bool
    let fileExtension: String
    let size: Int64
    /// Weighted by size, over the wanted files if there are any.
    let progress: Double
    /// The priority all files share, or nil if they differ.
    let priority: QBTFilePriority?
    let wanted: Wanted
    /// For a skipped file, the bytes of it in pieces the torrent has.
    let skippedBytes: Int64
    /// For a skipped file, whether those bytes are in pieces shared with a
    /// wanted file.
    let sharesPieces: Bool

    /// For sorting by the download checkbox.
    var wantedRank: Int {
        switch wanted {
        case .none: 0
        case .some: 1
        case .all: 2
        }
    }

    /// For sorting by priority; mixed folders sort first.
    var priorityRank: Int { priority?.rawValue ?? -1 }
}

/// The name cell of a file tree row: the disclosure chevron of a folder, an
/// optional control such as a checkbox, the icon and the name, indented by
/// the row's depth.
struct FileTreeNameCell<Accessory: View>: View {
    let name: String
    /// The full path, shown in the tooltip.
    let path: String
    let depth: Int
    let isFolder: Bool
    @Binding var isExpanded: Bool
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(spacing: 6) {
            if isFolder {
                Button {
                    isExpanded.toggle()
                } label: {
                    Image(systemName: "chevron.right")
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 12)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            } else {
                Spacer().frame(width: 12)
            }
            accessory
            Image(systemName: isFolder ? "folder" : "doc")
                .foregroundStyle(isFolder ? Color.accentColor : .secondary)
            Text(name)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(path)
        }
        .padding(.leading, CGFloat(depth) * 16)
    }
}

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

import Foundation
import Observation
import QBTBridge

/// One file in the details panel's Files tab. A value, so that rows that did
/// not change compare equal and SwiftUI leaves them alone.
struct TorrentFileRow: Identifiable, Equatable {
    let id: Int
    let path: String
    let fileExtension: String
    let kind: FileKind
    let size: Int64
    var progress: Double
    var priority: QBTFilePriority
    /// The file shares its first or last piece with a wanted file, so the
    /// bytes in that piece stay on disk while it is skipped.
    var sharesPieces = false

    var isWanted: Bool { priority != .ignored }
    /// The bytes of the file in pieces the torrent has.
    var downloaded: Int64 { Int64((progress * Double(size)).rounded()) }
    /// For sorting by the download checkbox.
    var wantedRank: Int { isWanted ? 1 : 0 }
    /// For sorting by priority.
    var priorityRank: Int { priority.rawValue }
}

/// A torrent's files for the Files tab, as a folder tree. The paths and
/// sizes are read once; each refresh reads only progress and priorities,
/// and changes only the rows whose values changed.
@MainActor
@Observable
final class FileListModel {
    /// All files, by index.
    private(set) var rows: [TorrentFileRow] = []
    /// The rows of the open folders and the files the filter lets through:
    /// folders first, then each level in the sort order.
    private(set) var shownRows: [FileTreeRow] = []
    private(set) var typeSummary = FileTypeSummary.empty
    /// For a finished torrent, the bytes of skipped files that only freeing
    /// with a recheck frees.
    private(set) var bytesFreedByRecheck: Int64 = 0

    var sortOrder = [KeyPathComparator(\FileTreeRow.name, comparator: .localizedStandard)] {
        didSet { updateShownRows() }
    }

    var typeFilter = FileTypeFilter.all {
        didSet {
            updateShownNodes()
            updateShownRows()
        }
    }

    /// The folders the user opened. All folders start closed, and all are
    /// open while a filter is active.
    private var expanded = Set<String>()

    @ObservationIgnored let torrentID: String
    @ObservationIgnored private var layout: QBTFileLayout?
    @ObservationIgnored private var firstPieces: [Int32] = []
    @ObservationIgnored private var lastPieces: [Int32] = []
    @ObservationIgnored private var states: QBTFileStates?
    @ObservationIgnored private var skippedFilesChangeCount = -1
    /// The top level of the tree; inside the folder, if the torrent has a
    /// single folder at the top.
    @ObservationIgnored private var roots: [TorrentFileNode] = []
    /// The tree the filter lets through, and its nodes by path.
    @ObservationIgnored private var shownRoots: [TorrentFileNode] = []
    @ObservationIgnored private var shownNodes: [String: TorrentFileNode] = [:]

    init(torrentID: String) {
        self.torrentID = torrentID
    }

    /// Reads the file states again; reads the layout again too after a
    /// rename, or when metadata has just arrived.
    func refresh(reloadingLayout: Bool = false) {
        if reloadingLayout || layout == nil {
            layout = QBTTorrentInspector.fileLayout(forTorrent: torrentID)
            firstPieces = layout?.firstPieces.values(Int32.self) ?? []
            lastPieces = layout?.lastPieces.values(Int32.self) ?? []
            states = nil
        }
        guard let layout, let newStates = QBTTorrentInspector.fileStates(forTorrent: torrentID) else {
            if !rows.isEmpty {
                rows = []
                roots = []
                updateShownNodes()
                updateShownRows()
            }
            return
        }
        // A seeding torrent's files rarely change: then nothing is redrawn.
        if let states, states.progress == newStates.progress, states.priorities == newStates.priorities {
            updateBytesFreedByRecheck(force: false)
            return
        }
        states = newStates
        updateBytesFreedByRecheck(force: true)

        let progress = newStates.progress.values(Double.self)
        let priorities = newStates.priorities.values(Int32.self).map { QBTFilePriority(rawValue: Int($0)) ?? .normal }
        let sharesPieces = sharedPieces(priorities, piecesCount: Int(layout.piecesCount))
        if rows.count != layout.paths.count || reloadingLayout {
            let sizes = layout.sizes.values(Int64.self)
            rows = layout.paths.enumerated().map { index, path in
                let fileExtension = FileKind.fileExtension(of: path)
                return TorrentFileRow(id: index, path: path, fileExtension: fileExtension,
                                      kind: FileKind(fileExtension: fileExtension), size: sizes[index],
                                      progress: progress[index], priority: priorities[index],
                                      sharesPieces: sharesPieces[index])
            }
            typeSummary = FileTypeSummary(fileExtensions: rows.map(\.fileExtension))
            let nodes = FileTree.nodes(paths: layout.paths, sizes: sizes)
            if nodes.count == 1, let children = nodes[0].children {
                roots = children
            } else {
                roots = nodes
            }
            updateShownNodes()
            updateShownRows()
            return
        }

        var updated = rows
        var changed = false
        for index in updated.indices {
            var row = updated[index]
            row.progress = progress[index]
            row.priority = priorities[index]
            row.sharesPieces = sharesPieces[index]
            if row != updated[index] {
                updated[index] = row
                changed = true
            }
        }
        if changed {
            rows = updated
            updateShownRows()
        }
    }

    var isFiltering: Bool { typeFilter != .all }

    func isExpanded(_ id: FileTreeRow.ID) -> Bool {
        isFiltering || expanded.contains(id)
    }

    func setExpanded(_ isExpanded: Bool, _ id: FileTreeRow.ID) {
        if isExpanded { expanded.insert(id) } else { expanded.remove(id) }
        updateShownRows()
    }

    /// Keeps a renamed folder, and the folders in it, open.
    func folderRenamed(from path: String, to newPath: String) {
        expanded = Set(expanded.map { id in
            if id == path { return newPath }
            if id.hasPrefix(path + "/") { return newPath + id.dropFirst(path.count) }
            return id
        })
    }

    /// The files of the given rows, the files below a folder included.
    func fileIndexes(of ids: some Collection<FileTreeRow.ID>) -> [Int] {
        var seen = Set<Int>()
        return ids.flatMap { shownNodes[$0]?.fileIndexes ?? [] }.filter { seen.insert($0).inserted }
    }

    /// The files and folders on disk, in the order the table shows them.
    func urlsOnDisk(of ids: Set<FileTreeRow.ID>) -> [URL] {
        guard !ids.isEmpty, let paths = QBTTorrentInspector.filePathsOnDisk(forTorrent: torrentID) else { return [] }
        return shownRows.compactMap { row in
            guard ids.contains(row.id), let node = shownNodes[row.id], let index = node.fileIndexes.first,
                  index < paths.count, index < rows.count else { return nil }
            // A folder is the path of a file in it, less the components below the folder.
            let below = rows[index].path.split(separator: "/").count - node.id.split(separator: "/").count
            var url = URL(fileURLWithPath: paths[index])
            for _ in 0..<below { url.deleteLastPathComponent() }
            return url
        }
    }

    func setPriority(_ priority: QBTFilePriority, of ids: some Collection<FileTreeRow.ID>) {
        setPriority(priority, ofFiles: fileIndexes(of: ids))
    }

    /// Checking a row downloads its skipped files at the normal priority,
    /// keeping the priority of the others; unchecking it skips them all.
    func setWanted(_ wanted: Bool, of ids: some Collection<FileTreeRow.ID>) {
        let indexes = fileIndexes(of: ids)
        guard wanted else {
            setPriority(.ignored, ofFiles: indexes)
            return
        }
        setPriority(.normal, ofFiles: indexes.filter { !rows[$0].isWanted })
    }

    private func setPriority(_ priority: QBTFilePriority, ofFiles ids: [Int]) {
        guard !ids.isEmpty else { return }
        QBTTorrentInspector.setPriority(priority, forFiles: ids.map { NSNumber(value: $0) }, ofTorrent: torrentID)
        if priority == .ignored {
            QBTSkippedFiles.freeSpace(forTorrent: torrentID)
        }
        refresh()
    }

    /// Downloads the files the filter shows, keeping their priority if they
    /// have one, and skips all others.
    func downloadOnlyShownFiles() {
        let shown = Set(shownRoots.flatMap(\.fileIndexes))
        let skipped = rows.filter { !shown.contains($0.id) && $0.isWanted }.map(\.id)
        let wanted = rows.filter { shown.contains($0.id) && !$0.isWanted }.map(\.id)
        if !wanted.isEmpty {
            QBTTorrentInspector.setPriority(.normal, forFiles: wanted.map { NSNumber(value: $0) }, ofTorrent: torrentID)
        }
        setPriority(.ignored, ofFiles: skipped)
        refresh()
    }

    func skipShownFiles() {
        setPriority(.ignored, ofFiles: shownRoots.flatMap(\.fileIndexes).filter { rows[$0].isWanted })
    }

    /// Frees all the space of skipped files, rechecking the torrent.
    func freeSpaceWithRecheck() {
        QBTSkippedFiles.freeSpaceWithRecheck(forTorrent: torrentID)
    }

    /// Looks at the files on disk only when the file states changed or
    /// space was freed since the last look.
    private func updateBytesFreedByRecheck(force: Bool) {
        let changeCount = QBTSkippedFiles.changeCount
        guard force || changeCount != skippedFilesChangeCount else { return }
        skippedFilesChangeCount = changeCount
        let bytes = QBTSkippedFiles.bytesFreedByRecheck(forTorrent: torrentID)
        if bytes != bytesFreedByRecheck {
            bytesFreedByRecheck = bytes
        }
    }

    /// For each file, whether a wanted file needs its first or last piece.
    private func sharedPieces(_ priorities: [QBTFilePriority], piecesCount: Int) -> [Bool] {
        var needed = [Bool](repeating: false, count: piecesCount)
        for index in priorities.indices where priorities[index] != .ignored {
            let first = Int(firstPieces[index]), last = Int(lastPieces[index])
            guard first <= last, first >= 0, last < piecesCount else { continue }
            for piece in first...last { needed[piece] = true }
        }
        return priorities.indices.map { index in
            let first = Int(firstPieces[index]), last = Int(lastPieces[index])
            guard first <= last, first >= 0, last < piecesCount else { return false }
            return needed[first] || needed[last]
        }
    }

    private func updateShownNodes() {
        shownRoots = FileTree.filtered(roots, "", type: typeFilter, fileExtensions: rows.map(\.fileExtension))
        var nodes: [String: TorrentFileNode] = [:]
        func add(_ level: [TorrentFileNode]) {
            for node in level {
                nodes[node.id] = node
                if let children = node.children { add(children) }
            }
        }
        add(shownRoots)
        shownNodes = nodes
    }

    private func updateShownRows() {
        var result: [FileTreeRow] = []
        func visit(_ nodes: [TorrentFileNode], depth: Int) {
            let level = nodes.map { row(of: $0, depth: depth) }
            let folders = level.filter(\.isFolder).sorted(using: sortOrder)
            let files = level.filter { !$0.isFolder }.sorted(using: sortOrder)
            for row in folders + files {
                result.append(row)
                if row.isExpanded, let children = shownNodes[row.id]?.children {
                    visit(children, depth: depth + 1)
                }
            }
        }
        visit(shownRoots, depth: 0)
        if result != shownRows {
            shownRows = result
        }
    }

    /// The row of a node, summing up the files below a folder.
    private func row(of node: TorrentFileNode, depth: Int) -> FileTreeRow {
        guard node.isFolder else {
            let file = rows[node.fileIndexes[0]]
            let skipped = !file.isWanted
            return FileTreeRow(id: node.id, name: node.name, depth: depth, isFolder: false, isExpanded: false,
                               fileExtension: file.fileExtension, size: file.size, progress: file.progress,
                               priority: file.priority, wanted: skipped ? .none : .all,
                               skippedBytes: skipped ? file.downloaded : 0, sharesPieces: skipped && file.sharesPieces)
        }
        var size: Int64 = 0, wantedSize: Int64 = 0
        var done = 0.0, wantedDone = 0.0
        var wantedCount = 0
        let priority = rows[node.fileIndexes[0]].priority
        var isMixed = false
        for index in node.fileIndexes {
            let file = rows[index]
            let bytes = file.progress * Double(file.size)
            size += file.size
            done += bytes
            if file.isWanted {
                wantedSize += file.size
                wantedDone += bytes
                wantedCount += 1
            }
            if file.priority != priority { isMixed = true }
        }
        let progress = wantedSize > 0 ? wantedDone / Double(wantedSize) : size > 0 ? done / Double(size) : 1
        let wanted: FileTreeRow.Wanted = wantedCount == 0 ? .none : wantedCount == node.fileIndexes.count ? .all : .some
        return FileTreeRow(id: node.id, name: node.name, depth: depth, isFolder: true, isExpanded: isExpanded(node.id),
                           fileExtension: "", size: size, progress: progress, priority: isMixed ? nil : priority,
                           wanted: wanted, skippedBytes: 0, sharesPieces: false)
    }
}

extension Data {
    /// The data as an array of plain values, as the bridge packs them.
    func values<T>(_ type: T.Type) -> [T] {
        withUnsafeBytes { Array($0.bindMemory(to: T.self)) }
    }
}

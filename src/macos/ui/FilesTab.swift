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

/// The torrent's files as a folder tree, with their priorities. Files and
/// the folders they are in can be renamed from the context menu.
struct FilesTab: View {
    /// What the rename sheet renames: a file or a folder, by its path.
    enum RenameTarget: Identifiable {
        case file(String)
        case folder(String)

        var id: String {
            switch self {
            case .file(let path): "file:" + path
            case .folder(let path): "folder:" + path
            }
        }

        var path: String {
            switch self {
            case .file(let path), .folder(let path): path
            }
        }
    }

    static let priorities: [(QBTFilePriority, LocalizedStringResource)] = [
        (.ignored, "Not downloaded"),
        (.normal, "Normal"),
        (.high, "High"),
        (.maximum, "Maximum"),
    ]

    let torrentID: String
    @State private var files: FileListModel?
    @State private var selection = Set<FileTreeRow.ID>()
    @State private var renaming: RenameTarget?
    @State private var isConfirmingFreeSpace = false

    private var rows: [FileTreeRow] { files?.shownRows ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            if let files, !files.rows.isEmpty {
                HStack {
                    FileTypeFilterBar(filter: Bindable(files).typeFilter, summary: files.typeSummary,
                                      downloadOnlyShown: files.downloadOnlyShownFiles,
                                      skipShown: files.skipShownFiles)
                    Spacer()
                    if files.bytesFreedByRecheck > 0 {
                        freeSpaceControls(files)
                    }
                }
                .barStyle()
            }
            table
        }
        .sheet(item: $renaming) { target in
            RenameSheet(title: titleFor(target), name: (target.path as NSString).lastPathComponent) { name in
                rename(target, to: name)
            }
        }
        .background {
            FileListRefresher(torrentID: torrentID, files: $files, selection: $selection)
        }
    }

    /// A finished torrent's skipped data is freed only on request, since
    /// the recheck that follows stops it seeding for a while.
    private func freeSpaceControls(_ files: FileListModel) -> some View {
        let bytes = Format.bytes(files.bytesFreedByRecheck)
        return HStack(spacing: 8) {
            Text("\(bytes) of skipped files can be freed")
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Button("Free Space…") { isConfirmingFreeSpace = true }
        }
        .confirmationDialog("Free \(bytes) of skipped files?", isPresented: $isConfirmingFreeSpace) {
            Button("Delete and Recheck", role: .destructive) { files.freeSpaceWithRecheck() }
        } message: {
            Text("The skipped files are deleted for good, not moved to the Trash. The torrent is then rechecked, and it does not seed until the check is done.")
        }
    }

    private var sortOrder: Binding<[KeyPathComparator<FileTreeRow>]> {
        Binding {
            files?.sortOrder ?? []
        } set: { order in
            files?.sortOrder = order
        }
    }

    private var table: some View {
        Table(rows, selection: $selection, sortOrder: sortOrder) {
            TableColumn("Download", value: \.wantedRank) { (row: FileTreeRow) in
                Toggle(sources: wantedSources(row), isOn: \.self) {
                    Text("Download")
                }
                .toggleStyle(.checkbox)
                .labelsHidden()
                .help(row.isFolder ? "Whether the files in this folder are downloaded" : "Whether this file is downloaded")
            }
            .width(56)
            TableColumn("Name", value: \.name, comparator: .localizedStandard) { (row: FileTreeRow) in
                FileTreeNameCell(name: row.name, path: row.id, depth: row.depth, isFolder: row.isFolder,
                                 isExpanded: expansion(of: row)) {
                    EmptyView()
                }
                .densityRow()
            }
            .width(min: 120, ideal: 220)
            TableColumn("Type", value: \.fileExtension) { (row: FileTreeRow) in
                Text(row.fileExtension)
                    .foregroundStyle(.secondary)
            }
            .width(min: 36, ideal: 44)
            TableColumn("Size", value: \.size) { (row: FileTreeRow) in
                Text(Format.bytes(row.size)).monospacedDigit()
            }
            .width(64)
            TableColumn("Progress", value: \.progress) { (row: FileTreeRow) in
                ProgressCell(row: row)
            }
            .width(min: 56, ideal: 72)
            TableColumn("Priority", value: \.priorityRank) { (row: FileTreeRow) in
                PopUpMenuText(title: row.priority.map(Self.title(of:)) ?? String(localized: "Mixed")) {
                    Self.priorities.map { priority, title in
                        .init(title: String(localized: title), isChecked: priority == row.priority) {
                            setPriority(priority, [row.id])
                        }
                    }
                }
            }
            .width(min: 90, ideal: 110)
        }
        .columnsSizeToFit()
        .onKeyPress(.space) {
            toggleQuickLook(selection)
            return .handled
        }
        .onChange(of: selection) {
            QuickLookPreview.shared.selectionChanged(.files(torrentID: torrentID), urls: quickLookURLs(selection))
        }
        .contextMenu(forSelectionType: FileTreeRow.ID.self) { indexes in
            menu(indexes)
        }
        .overlay {
            if files?.rows.isEmpty ?? true {
                ContentUnavailableView("No File List Yet", systemImage: "doc",
                                       description: Text("The file list shows once the torrent's metadata has been downloaded."))
            }
        }
    }

    private static func title(of priority: QBTFilePriority) -> String {
        let title = priorities.first { $0.0 == priority }?.1 ?? "Normal"
        return String(localized: title)
    }

    @ViewBuilder
    private func menu(_ indexes: Set<FileTreeRow.ID>) -> some View {
        if !indexes.isEmpty {
            Button("Quick Look") { toggleQuickLook(indexes) }
                .keyboardShortcut(.space, modifiers: [])
            Divider()
            Menu("Priority") {
                ForEach(Self.priorities, id: \.0) { priority, title in
                    Button(String(localized: title)) { setPriority(priority, indexes) }
                }
            }
            if indexes.count == 1, let row = rows.first(where: { indexes.contains($0.id) }) {
                Divider()
                Button("Rename…") { renaming = row.isFolder ? .folder(row.id) : .file(row.id) }
                let folders = Self.folders(of: row.id)
                if !folders.isEmpty {
                    Menu("Rename Folder") {
                        ForEach(folders, id: \.self) { folder in
                            Button(folder) { renaming = .folder(folder) }
                        }
                    }
                }
            }
        }
    }

    private func titleFor(_ target: RenameTarget) -> LocalizedStringKey {
        switch target {
        case .file: "Rename File"
        case .folder: "Rename Folder"
        }
    }

    /// The folders a file or folder is in, outermost first: "a/b/c.txt"
    /// gives "a", "a/b".
    private static func folders(of path: String) -> [String] {
        let parts = path.split(separator: "/").dropLast()
        return parts.indices.map { parts[...$0].joined(separator: "/") }
    }

    private func rename(_ target: RenameTarget, to name: String) -> String? {
        let parent = (target.path as NSString).deletingLastPathComponent
        let newPath = parent.isEmpty ? name : parent + "/" + name
        guard newPath != target.path else { return nil }
        let error = switch target {
        case .file(let path): QBTTorrentOptions.renameFile(atPath: path, to: newPath, ofTorrent: torrentID)
        case .folder(let path): QBTTorrentOptions.renameFolder(atPath: path, to: newPath, ofTorrent: torrentID)
        }
        if error == nil, case .folder(let path) = target {
            files?.folderRenamed(from: path, to: newPath)
        }
        files?.refresh(reloadingLayout: true)
        return error
    }

    /// The files and folders on disk, in the order the table shows them.
    private func quickLookURLs(_ indexes: Set<FileTreeRow.ID>) -> [URL] {
        files?.urlsOnDisk(of: indexes) ?? []
    }

    private func toggleQuickLook(_ indexes: Set<FileTreeRow.ID>) {
        QuickLookPreview.shared.toggle(.files(torrentID: torrentID), urls: quickLookURLs(indexes))
    }

    private func setPriority(_ priority: QBTFilePriority, _ indexes: Set<FileTreeRow.ID>) {
        files?.setPriority(priority, of: indexes)
    }

    /// The checkbox's state: two sources that differ give it the mixed
    /// state of a folder whose files differ. Only the first one acts.
    private func wantedSources(_ row: FileTreeRow) -> [Binding<Bool>] {
        let set = Binding { row.wanted != .none } set: { wanted in
            files?.setWanted(wanted, of: [row.id])
        }
        guard row.wanted == .some else { return [set] }
        return [set, Binding { false } set: { _ in }]
    }

    private func expansion(of row: FileTreeRow) -> Binding<Bool> {
        Binding {
            row.isExpanded
        } set: { isExpanded in
            files?.setExpanded(isExpanded, row.id)
        }
    }
}

/// A file's or folder's progress; for a skipped file, the data it still
/// has on disk.
private struct ProgressCell: View {
    let row: FileTreeRow

    var body: some View {
        if row.skippedBytes > 0 {
            let note = row.sharesPieces
                ? String(localized: "Kept \(Format.bytes(row.skippedBytes)), shared with other files")
                : String(localized: "Downloaded \(Format.bytes(row.skippedBytes)), skipped")
            Text(note)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .help(note)
        } else {
            Text(Format.percent(row.progress)).monospacedDigit()
        }
    }
}

/// Refreshes the file list on each tick of the session model. A view of its
/// own, so that the ticks don't make the table build its rows again.
private struct FileListRefresher: View {
    @Environment(SessionModel.self) private var model
    let torrentID: String
    @Binding var files: FileListModel?
    @Binding var selection: Set<FileTreeRow.ID>

    var body: some View {
        Color.clear
            .task(id: TaskKey(id: torrentID, tick: model.refreshCount)) {
                if files?.torrentID != torrentID {
                    files = FileListModel(torrentID: torrentID)
                    selection = []
                }
                files?.refresh()
            }
    }
}

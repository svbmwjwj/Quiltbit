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

/// The torrent's files, with a checkbox and a priority for each file and
/// folder, as the Qt UI's TorrentContentWidget offers them.
struct AddTorrentFileList: View {
    let content: TorrentContent
    @State private var filter = ""
    @State private var typeFilter = FileTypeFilter.all
    @State private var sortOrder = [KeyPathComparator(\FileRow.name, comparator: .localizedStandard)]
    /// Folders the user closed. All folders start open.
    @State private var collapsed = Set<String>()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Filter files", text: $filter, prompt: Text("Filter files"))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 240)
                Spacer()
                Button("Select All") { content.setAllWanted(true) }
                Button("Select None") { content.setAllWanted(false) }
            }
            FileTypeFilterBar(filter: $typeFilter,
                              summary: FileTypeSummary(fileExtensions: content.fileExtensions),
                              downloadOnlyShown: { content.setOnlyWanted(shownFiles) },
                              skipShown: { content.setSkipped(shownFiles) })
            Table(rows, sortOrder: $sortOrder) {
                TableColumn("Name", value: \.name, comparator: .localizedStandard) { row in
                    NameCell(content: content, row: row, isExpanded: expansion(of: row.node))
                        .densityRow()
                }
                .width(min: 200, ideal: 340)
                TableColumn("Type", value: \.fileExtension) { row in
                    Text(row.fileExtension)
                        .foregroundStyle(.secondary)
                }
                .width(min: 36, ideal: 48)
                TableColumn("Size", value: \.size) { row in
                    Text(Format.bytes(row.node.size))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .width(min: 70, ideal: 90)
                TableColumn("Priority", value: \.priorityRank) { row in
                    PriorityCell(content: content, node: row.node)
                }
                .width(min: 110, ideal: 130)
            }
            .tableStyle(.bordered(alternatesRowBackgrounds: true))
            .columnsSizeToFit()
            Text("\(content.wantedCount) of \(content.sizes.count) files selected, \(Format.bytes(content.wantedSize)) of \(Format.bytes(content.totalSize))")
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var isFiltering: Bool { !filter.isEmpty || typeFilter != .all }

    /// The files the filters let through.
    private var shownFiles: Set<Int> {
        Set(content.filtered(filter, type: typeFilter).flatMap(\.fileIndexes))
    }

    /// The visible nodes, in order, with their depth. Folders come first,
    /// then each level is sorted by the sort order. While filtering, every
    /// folder is open.
    private var rows: [FileRow] {
        var result: [FileRow] = []
        func visit(_ nodes: [TorrentFileNode], depth: Int) {
            let level = nodes.map { FileRow(node: $0, depth: depth, priority: content.priority(of: $0)) }
            let folders = level.filter(\.node.isFolder).sorted(using: sortOrder)
            let files = level.filter { !$0.node.isFolder }.sorted(using: sortOrder)
            for row in folders + files {
                result.append(row)
                if let children = row.node.children, isFiltering || !collapsed.contains(row.node.id) {
                    visit(children, depth: depth + 1)
                }
            }
        }
        visit(content.filtered(filter, type: typeFilter), depth: 0)
        return result
    }

    private func expansion(of node: TorrentFileNode) -> Binding<Bool> {
        Binding {
            isFiltering || !collapsed.contains(node.id)
        } set: { isExpanded in
            if isExpanded { collapsed.remove(node.id) } else { collapsed.insert(node.id) }
        }
    }
}

private struct FileRow: Identifiable {
    let node: TorrentFileNode
    let depth: Int
    /// The priority all files of the node share, or nil if they differ.
    let priority: QBTDownloadPriority?

    var id: String { node.id }
    var name: String { node.name }
    var size: Int64 { node.size }
    var fileExtension: String { node.isFolder ? "" : FileKind.fileExtension(of: node.name) }
    /// For sorting by priority; mixed folders sort first.
    var priorityRank: Int { priority?.rawValue ?? -1 }
}
private struct NameCell: View {
    let content: TorrentContent
    let row: FileRow
    @Binding var isExpanded: Bool

    var body: some View {
        let node = row.node
        FileTreeNameCell(name: node.name, path: node.id, depth: row.depth, isFolder: node.isFolder,
                         isExpanded: $isExpanded) {
            // One binding per file gives the checkbox its mixed state.
            Toggle(sources: node.fileIndexes.map { index in
                Binding { content.isWanted(index) } set: { content.setWanted($0, index) }
            }, isOn: \.self) {
                EmptyView()
            }
            .toggleStyle(.checkbox)
            .labelsHidden()
        }
    }
}

private struct PriorityCell: View {
    static let priorities: [(QBTDownloadPriority, LocalizedStringResource)] = [
        (.ignored, "Do not download"),
        (.normal, "Normal"),
        (.high, "High"),
        (.maximum, "Maximum"),
    ]

    let content: TorrentContent
    let node: TorrentFileNode

    var body: some View {
        let current = content.priority(of: node)
        PopUpMenuText(title: current.map(Self.title(of:)) ?? String(localized: "Mixed")) {
            Self.priorities.map { priority, title in
                .init(title: String(localized: title), isChecked: priority == current) {
                    content.setPriority(priority, of: node)
                }
            }
        }
    }

    private static func title(of priority: QBTDownloadPriority) -> String {
        String(localized: priorities.first { $0.0 == priority }?.1 ?? "Normal")
    }
}

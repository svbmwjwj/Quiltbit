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

/// Creates, edits and removes categories, from the filter menu's
/// Categories submenu. A category's folder is where its torrents are
/// saved, so changing it is kept one menu away.
struct ManageCategoriesSheet: View {
    @Environment(SessionModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var selection: CategoryItem.ID?
    @State private var editedCategory: CategoryEditor.Mode?

    private var selected: CategoryItem? {
        model.categories.first { $0.id == selection }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Categories")
                .font(.headline)
            Text("Torrents in a category are saved to its folder.")
                .font(.callout)
                .foregroundStyle(.secondary)
            list
            ManageListButtons(
                add: { editedCategory = .create },
                remove: { selected.map(remove) },
                isRemoveDisabled: selected == nil
            ) {
                Button("Edit…") { selected.map(edit) }
                    .disabled(selected == nil)
                Button("Show in Finder") { selected.map(reveal) }
                    .disabled(selected == nil)
            }
        }
        .padding(20)
        .frame(width: 520)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .sheet(item: $editedCategory) { mode in
            CategoryEditor(mode: mode)
        }
    }

    private var list: some View {
        List(selection: $selection) {
            ForEach(model.categories) { category in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: category.name)
                    Text(verbatim: category.savePath)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .badge(model.count(.category(category.name)))
            }
        }
        .listStyle(.bordered(alternatesRowBackgrounds: true))
        .frame(height: 280)
        .contextMenu(forSelectionType: CategoryItem.ID.self) { ids in
            if let category = model.categories.first(where: { ids.contains($0.id) }) {
                Button("Edit…") { edit(category) }
                Button("Show in Finder") { reveal(category) }
                Divider()
                Button("Remove Category", role: .destructive) { remove(category) }
            }
        } primaryAction: { ids in
            model.categories.first { ids.contains($0.id) }.map(edit)
        }
        .onDeleteCommand { selected.map(remove) }
        .overlay {
            if model.categories.isEmpty {
                Text("No Categories")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func edit(_ category: CategoryItem) {
        editedCategory = .edit(category)
    }

    private func reveal(_ category: CategoryItem) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: category.savePath)])
    }

    private func remove(_ category: CategoryItem) {
        model.removeCategory(category.name)
        selection = nil
    }
}

/// The add and remove buttons under a list in a manage sheet, as in the
/// system's settings, then the sheet's other buttons.
struct ManageListButtons<Extra: View>: View {
    let add: () -> Void
    let remove: () -> Void
    let isRemoveDisabled: Bool
    @ViewBuilder let extra: Extra

    var body: some View {
        HStack(spacing: 8) {
            Button(action: add) {
                Image(systemName: "plus")
                    .frame(width: 16, height: 16)
            }
            .help("Add")
            Button(action: remove) {
                Image(systemName: "minus")
                    .frame(width: 16, height: 16)
            }
            .help("Remove")
            .disabled(isRemoveDisabled)
            Spacer()
            extra
        }
    }
}

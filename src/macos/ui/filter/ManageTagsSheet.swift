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

/// Creates and removes tags, from the filter menu's Tags submenu. Torrents
/// get their tags from their context menu.
struct ManageTagsSheet: View {
    @Environment(SessionModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var selection: String?
    @State private var isCreating = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tags")
                .font(.headline)
            list
            ManageListButtons(
                add: { isCreating = true },
                remove: { selection.map(remove) },
                isRemoveDisabled: selection == nil
            ) {
                EmptyView()
            }
        }
        .padding(20)
        .frame(width: 400)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .sheet(isPresented: $isCreating) {
            TagsSheet(ids: [])
        }
    }

    private var list: some View {
        List(selection: $selection) {
            ForEach(model.tags, id: \.self) { tag in
                Text(verbatim: tag)
                    .badge(model.count(.tag(tag)))
            }
        }
        .listStyle(.bordered(alternatesRowBackgrounds: true))
        .frame(height: 280)
        .contextMenu(forSelectionType: String.self) { tags in
            if let tag = tags.first {
                Button("Remove Tag", role: .destructive) { remove(tag) }
            }
        }
        .onDeleteCommand { selection.map(remove) }
        .overlay {
            if model.tags.isEmpty {
                Text("No Tags")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func remove(_ tag: String) {
        model.deleteTag(tag)
        selection = nil
    }
}

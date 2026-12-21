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

/// The context menu's "More" submenu: the actions used less often.
struct TorrentOptionsMenu: View {
    @Environment(SessionModel.self) private var model
    let ids: Set<TorrentItem.ID>

    var body: some View {
        Menu("More") {
            if ids.count == 1, let torrent = model.torrents(ids).first {
                Button("Rename…") { model.torrentSheet = .rename(torrent) }
            }
            Button("Limits…") { model.torrentSheet = .options(ids) }
            CopyMenu(ids: ids)
            Divider()
            Button("Force Recheck") { model.recheck(ids) }
            Button("Force Reannounce") { model.reannounce(ids) }
            if model.isQueueingEnabled {
                Menu("Queue") {
                    Button("Move Up") { model.moveInQueue(ids, .up) }
                    Button("Move Down") { model.moveInQueue(ids, .down) }
                    Divider()
                    Button("Move to Top") { model.moveInQueue(ids, .top) }
                    Button("Move to Bottom") { model.moveInQueue(ids, .bottom) }
                }
            }
            Divider()
            Button("Export .torrent…") { model.exportTorrents(ids) }
        }
    }
}

struct TagsMenu: View {
    @Environment(SessionModel.self) private var model
    let ids: Set<TorrentItem.ID>

    var body: some View {
        let torrents = model.torrents(ids)
        Menu("Tags") {
            Button("Add Tags…") { model.torrentSheet = .addTags(ids) }
            Button("Remove All Tags") { model.removeAllTags(from: ids) }
                .disabled(torrents.allSatisfy { $0.tags.isEmpty })
            if !model.tags.isEmpty {
                Divider()
                ForEach(model.tags, id: \.self) { tag in
                    Toggle(tag, isOn: Binding {
                        !torrents.isEmpty && torrents.allSatisfy { $0.tags.contains(tag) }
                    } set: { isOn in
                        if isOn {
                            model.addTag(tag, to: ids)
                        } else {
                            model.removeTag(tag, from: ids)
                        }
                    })
                }
            }
        }
    }
}

/// Copies names, info hashes and content paths of the selected torrents,
/// one per line. The info hash is v1, or v2 for torrents that have only v2.
struct CopyMenu: View {
    @Environment(SessionModel.self) private var model
    let ids: Set<TorrentItem.ID>

    var body: some View {
        let torrents = model.torrents(ids)
        let hashes = model.options(ids).map { $0.infoHashV1.isEmpty ? $0.infoHashV2 : $0.infoHashV1 }.filter { !$0.isEmpty }
        Menu("Copy") {
            Button("Name") { model.copy(torrents.map(\.name)) }
            Button("Info Hash") { model.copy(hashes) }
                .disabled(hashes.isEmpty)
            if model.isBTMode, !torrents.isEmpty, torrents.allSatisfy({ !$0.isPrivateTorrent }) {
                Button("Magnet Link") { model.copyMagnetLinks(ids) }
            }
            Button("Content Path") { model.copy(torrents.map(\.contentPath)) }
        }
    }
}

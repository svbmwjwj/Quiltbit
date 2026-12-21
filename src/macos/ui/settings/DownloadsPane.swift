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
import QuiltbitServices
import SwiftUI

/// Where torrents are saved and how they are added. The options few users
/// change, such as file names and disk tuning, are left at fixed values.
struct DownloadsPane: View {
    @State private var revision = 0
    private let storage = StorageTuning.shared
    @Bindable private var spaceGuard = SpaceGuard.shared
    private static let freeSpaceChoices: [Int64] = [5, 10, 20, 30, 50, 100].map { $0 * 1_000_000_000 }

    var body: some View {
        let _ = revision
        Form {
            Section {
                FolderField(title: "Default save folder", path: setting($revision, get: { QBTSettings.savePath }, set: { QBTSettings.savePath = $0; storage.refresh() }))
                Toggle("Keep unfinished torrents in another folder", isOn: setting($revision, get: { QBTSettings.downloadPathEnabled }, set: { QBTSettings.downloadPathEnabled = $0; storage.refresh() }))
                if QBTSettings.downloadPathEnabled {
                    FolderField(title: "Unfinished torrents", path: setting($revision, get: { QBTSettings.downloadPath }, set: { QBTSettings.downloadPath = $0; storage.refresh() }))
                }
                Toggle(isOn: setting($revision, get: { QBTSettings.automaticTorrentManagement }, set: { QBTSettings.automaticTorrentManagement = $0 })) {
                    Text("Save new torrents to their category's folder")
                    Text("Changing a torrent's category then moves its files.")
                }
            } header: {
                Text("Save location")
            }
            Section {
                Picker(selection: $spaceGuard.minimumFreeSpace) {
                    ForEach(freeSpaceChoices, id: \.self) { bytes in
                        Text(Format.bytes(bytes)).tag(bytes)
                    }
                } label: {
                    Text("Keep free on each drive")
                    Text("When a drive gets this low, downloads on it stop, and start again once space is freed. Seeding goes on.")
                }
            } header: {
                Text("Drives")
            } footer: {
                // Tuned for the slowest drive torrents are saved on.
                VStack(alignment: .leading, spacing: 4) {
                    Text("Disk settings are tuned automatically.")
                    if storage.needsRestart {
                        Label {
                            Text("Restart Quiltbit to finish tuning.")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.yellow)
                        }
                    }
                }
            }
            Section("Adding torrents") {
                Toggle("Show the Add Torrent dialog", isOn: setting($revision, get: { QBTAddTorrentDefaults.dialogEnabled }, set: { QBTAddTorrentDefaults.dialogEnabled = $0 }))
                Toggle("Add torrents stopped", isOn: setting($revision, get: { QBTSettings.addTorrentStopped }, set: { QBTSettings.addTorrentStopped = $0 }))
            }
        }
    }

    /// The choices, with the current value if it was set elsewhere.
    private var freeSpaceChoices: [Int64] {
        Set(Self.freeSpaceChoices + [spaceGuard.minimumFreeSpace]).sorted()
    }
}

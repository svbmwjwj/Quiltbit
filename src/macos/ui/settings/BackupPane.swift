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

/// Backing up this profile's configuration, and bringing torrents over from
/// another client.
struct BackupPane: View {
    @Environment(SessionModel.self) private var model
    /// qBittorrent and Transmission found on this Mac, looked for each time
    /// the pane shows.
    @State private var detections: [MigrationDetection] = []
    @State private var isConnecting = false
    /// Importing from other clients is hidden for now; the import code is
    /// kept so that setting this to true brings the section back.
    private static let showsClientImport = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Export the settings and the torrent list") {
                    Button("Export…") { ConfigurationCommands.exportConfiguration() }
                }
                LabeledContent("Replace them with an exported configuration") {
                    Button("Import…") { ConfigurationCommands.importConfiguration() }
                }
            } header: {
                Text("Configuration")
            } footer: {
                Text("The export is one zip file, without the downloaded files. Import replaces the current configuration and keeps it in a backup folder.")
            }
            if Self.showsClientImport {
                Section {
                    ForEach(detections) { detection in
                        LabeledContent(detection.title) {
                            Button("Import…") {
                                MigrationCommands.importTorrents(from: detection.source, folder: detection.source.defaultFolder)
                            }
                        }
                    }
                    LabeledContent("qBittorrent on the local network") {
                        Button("Connect…") { isConnecting = true }
                    }
                    LabeledContent("From another folder") {
                        HStack {
                            Button("qBittorrent…") { MigrationCommands.importTorrents(from: .qBittorrent) }
                            Button("Transmission…") { MigrationCommands.importTorrents(from: .transmission) }
                        }
                    }
                } header: {
                    Text("Move From Another Client")
                } footer: {
                    Text(model.isBTMode
                         ? "Adds the torrents of qBittorrent 4 or 5, or Transmission 3 or 4, with their save paths, categories, tags and upload totals, so that they keep seeding without downloading again. Quit the other client first."
                         : "Adds the private torrents of qBittorrent 4 or 5, or Transmission 3 or 4, with their save paths, categories, tags and upload totals, so that they keep seeding without downloading again. Quit the other client first.")
                }
            }
        }
        .onAppear { if Self.showsClientImport { detections = MigrationDetection.detect() } }
        .sheet(isPresented: $isConnecting) { RemoteImportSheet() }
    }
}

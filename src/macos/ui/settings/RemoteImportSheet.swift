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

/// Asks for the address and login of qBittorrent's Web UI on the local
/// network or on this Mac, reads its torrents, then hands them to the
/// import's confirmation. The password is not kept.
struct RemoteImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("Migration/RemoteAddress") private var address = ""
    @AppStorage("Migration/RemoteUsername") private var username = ""
    @State private var password = ""
    @State private var status: Status = .idle

    private enum Status: Equatable {
        case idle
        case reading(done: Int, total: Int)
        case failed(String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section {
                    TextField("Web UI address", text: $address, prompt: Text(verbatim: "http://192.168.1.10:8080"))
                    TextField("Username", text: $username)
                    SecureField("Password", text: $password)
                } header: {
                    Text("qBittorrent on the Local Network")
                } footer: {
                    Text("Turn on the Web UI in qBittorrent (Tools > Options > Web UI). Needs qBittorrent 4.5 or later. The torrents' files must be reachable from this Mac at the same paths, or they are added stopped.")
                }
            }
            .formStyle(.grouped)
            .disabled(isReading)

            HStack {
                statusText
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Read Torrents") { read() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isReading || address.isEmpty)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 480)
    }

    private var isReading: Bool {
        if case .reading = status { true } else { false }
    }

    @ViewBuilder private var statusText: some View {
        switch status {
        case .idle:
            EmptyView()
        case let .reading(done, total):
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Group {
                    if total > 0 {
                        Text("Reading torrents: \(done) of \(total)")
                    } else {
                        Text("Connecting…")
                    }
                }
                .foregroundStyle(.secondary)
            }
        case let .failed(message):
            Text(message)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func read() {
        status = .reading(done: 0, total: 0)
        let targets = ProfileFolders.current
        let allowPublic = QBTSettings.torrentMode == .bt
        let (address, username, password) = (address, username, password)
        Task {
            do {
                let scan = try await MigrationRemote.scan(address: address, username: username, password: password, targets: targets, allowPublic: allowPublic) { done, total in
                    Task { @MainActor in status = .reading(done: done, total: total) }
                }
                let host = (try? QBittorrentWebAPI(address: address).base.host()) ?? address
                dismiss()
                await MigrationCommands.stageAndConfirm(scan, from: .qBittorrent, targets: targets, remote: host)
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }
}

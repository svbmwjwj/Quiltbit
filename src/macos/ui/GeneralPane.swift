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
import QBTBridge
import ServiceManagement
import SwiftUI

/// How the app fits in with macOS: login, default app and confirmations.
struct GeneralPane: View {
    @Environment(SessionModel.self) private var model
    @Bindable private var desktop = DesktopIntegration.shared
    @State private var loginItemStatus = LoginItem.status
    @State private var opensWindowAtLogin = LoginItem.opensWindow
    @State private var torrentFileHandler = DefaultApp.torrentFileHandler
    @State private var magnetLinkHandler = DefaultApp.magnetLinkHandler
    @State private var isConfirmingPTMode = false
    @State private var pendingPublicCount = 0
    @State private var errorMessage: String?
    @State private var revision = 0

    var body: some View {
        let _ = revision
        Form {
            Section {
                Toggle("Open at login", isOn: Binding {
                    loginItemStatus == .enabled || loginItemStatus == .requiresApproval
                } set: { enabled in
                    do {
                        try LoginItem.setEnabled(enabled)
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                    loginItemStatus = LoginItem.status
                })
                // A login item outlives the test build in System Settings.
                .disabled(CoreLauncher.isTestBuild)
                if loginItemStatus == .requiresApproval {
                    LabeledContent {
                        Button("Open Login Items Settings…") { LoginItem.openSettings() }
                    } label: {
                        Text("Allow Quiltbit in Login Items to finish.")
                            .foregroundStyle(.secondary)
                    }
                }
                if loginItemStatus == .enabled, CoreLauncher.status == .background {
                    Picker("At login", selection: Binding { opensWindowAtLogin } set: { opensWindow in
                        LoginItem.opensWindow = opensWindow
                        opensWindowAtLogin = opensWindow
                    }) {
                        Text("Seed in the background").tag(false)
                        Text("Open the window").tag(true)
                    }
                }
                // The row above has the same button.
                if CoreLauncher.status == .turnedOff, loginItemStatus != .requiresApproval {
                    LabeledContent("Background") {
                        Button("Open Login Items Settings…") { LoginItem.openSettings() }
                    }
                }
            } footer: {
                switch CoreLauncher.status {
                case .background:
                    Text("Quiltbit keeps seeding in the background after you quit it. To stop seeding, hold Option and choose Quit Quiltbit Completely.")
                case .turnedOff:
                    Text("Background activity is turned off for Quiltbit in System Settings, so quitting Quiltbit stops seeding.")
                case .failed:
                    Text("Quiltbit couldn’t start seeding in the background, so quitting it stops seeding.")
                case .testBuild:
                    // Test builds only; not translated.
                    Text(verbatim: "This test build runs the core in the app and registers no background item, so quitting it stops seeding.")
                }
            }
            Section {
                Toggle("Ask before quitting while torrents are transferring", isOn: $desktop.confirmsQuit)
                Toggle("Ask before removing torrents", isOn: setting($revision, get: { QBTBehaviorSettings.confirmTorrentDeletion }, set: { QBTBehaviorSettings.confirmTorrentDeletion = $0 }))
            } header: {
                Text("Confirmations")
            } footer: {
                Text("Without asking, Remove keeps the torrents' files.")
            }
            Section {
                Picker("Mode", selection: Binding {
                    model.torrentMode
                } set: { newMode in
                    if newMode == .pt && model.publicTorrentCount > 0 {
                        pendingPublicCount = model.publicTorrentCount
                        isConfirmingPTMode = true
                    } else {
                        model.setTorrentMode(newMode)
                        revision += 1
                    }
                }) {
                    Text("PT mode: private torrents only").tag(QBTTorrentMode.pt)
                    Text("BT mode: all torrents").tag(QBTTorrentMode.bt)
                }
            } header: {
                Text("Torrents")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("BT mode adds public torrents and magnet links and turns on DHT, PeX and Local Peer Discovery for them. Private torrents always follow private-tracker rules. Switching back to PT mode stops and hides public torrents.")
                    if QBTSettings.torrentModeRestartRequired {
                        Label {
                            Text("Restart Quiltbit for Peer Exchange (PeX) to take effect.")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.yellow)
                        }
                    }
                }
            }
            Section("Default app") {
                LabeledContent("Torrent files", value: appName(torrentFileHandler))
                if model.isBTMode {
                    LabeledContent("Magnet links", value: appName(magnetLinkHandler))
                }
                Button("Make Quiltbit the Default App") {
                    Task {
                        do {
                            try await DefaultApp.makeThisAppDefault(includeMagnets: model.isBTMode)
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                        refresh()
                    }
                }
                .disabled(DefaultApp.isThisApp(torrentFileHandler) && (!model.isBTMode || DefaultApp.isThisApp(magnetLinkHandler)))
            }
        }
        .task { refresh() }
        // The user may have changed these in System Settings meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
        .alert("Switch to PT mode?", isPresented: $isConfirmingPTMode) {
            Button("Switch to PT Mode", role: .destructive) {
                model.setTorrentMode(.pt)
                revision += 1
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if pendingPublicCount == 1 {
                Text("1 public torrent will be stopped and hidden until you switch back to BT mode.")
            } else {
                Text("\(pendingPublicCount) public torrents will be stopped and hidden until you switch back to BT mode.")
            }
        }
        .alert("The setting could not be changed.", isPresented: Binding {
            errorMessage != nil
        } set: { shown in
            if !shown { errorMessage = nil }
        }) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func refresh() {
        loginItemStatus = LoginItem.status
        torrentFileHandler = DefaultApp.torrentFileHandler
        magnetLinkHandler = DefaultApp.magnetLinkHandler
    }

    private func appName(_ url: URL?) -> String {
        guard let url else { return String(localized: "None") }
        let name = FileManager.default.displayName(atPath: url.path)
        return DefaultApp.isThisApp(url) ? String(localized: "\(name) (this app)") : name
    }
}

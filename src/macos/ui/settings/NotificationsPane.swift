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

/// Notifications, and the transfer speeds on the Dock icon and in the menu
/// bar.
struct NotificationsPane: View {
    @Bindable private var desktop = DesktopIntegration.shared
    @State private var areNotificationsDenied = false

    var body: some View {
        Form {
            Section {
                Toggle("Show notifications", isOn: $desktop.areNotificationsEnabled)
                Toggle("Also when a torrent is added", isOn: $desktop.areTorrentAddedNotificationsEnabled)
                    .disabled(!desktop.areNotificationsEnabled)
                if desktop.areNotificationsEnabled, areNotificationsDenied {
                    LabeledContent {
                        Button("Open Notification Settings…", action: openNotificationSettings)
                    } label: {
                        Text("Notifications are turned off for Quiltbit in System Settings.")
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("For finished downloads, torrents that could not be added, and disk errors.")
            }
            Section("Dock and menu bar") {
                Toggle("Show transfer speeds on the Dock icon", isOn: $desktop.isSpeedInDockShown)
                Toggle("Show transfer speeds in the menu bar", isOn: $desktop.isMenuBarItemShown)
            }
        }
        .task { refresh() }
        // The user may have changed this in System Settings meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
        .onChange(of: desktop.areNotificationsEnabled) { refresh() }
    }

    private func refresh() {
        Task {
            areNotificationsDenied = await desktop.notifier.isDenied()
        }
    }

    private func openNotificationSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") {
            NSWorkspace.shared.open(url)
        }
    }
}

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
import QuiltbitServices

/// Starts what runs beside the session in QuiltbitCore, the background core:
/// the safety services, notifications while no app listens, and the
/// connection apps reach the core through. Called by main.cpp once the
/// session exists.
@_cdecl("qbt_macos_start_core")
public func startCore() {
    MainActor.assumeIsolated {
        CoreHost.start()
    }
}

@MainActor
enum CoreHost {
    private static let notifier = Notifier()

    static func start() {
        FixedSettings.apply()
        notifier.onOpenTorrent = { _ in openApp() }
        notifier.onOpenApp = { openApp() }
        notifier.start(requestingAuthorization: false)
        CoreServices.start { volumeName, freeSpace in
            guard let notification = DesktopIntegration.lowSpaceNotification(volumeName: volumeName, freeSpace: freeSpace) else { return }
            post(notification)
        }
        CoreServices.publish()
        QBTDesktopEvents.shared.onEvent = { event in
            // An open app posts it, and opens the torrent when clicked.
            guard !QBTServiceHub.forwardDesktopEvent(event),
                  let notification = DesktopIntegration.notification(for: event)
            else { return }
            post(notification)
        }
        // Refreshes once, so that the services see the torrents restored so far.
        CoreTorrents.shared.refresh()
        QBTCoreServer.start()
    }

    private static func post(_ notification: DesktopIntegration.Notification) {
        notifier.post(title: notification.title, body: notification.body, torrentID: notification.torrentID)
    }

    private static func openApp() {
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration())
    }
}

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

/// Settings that the settings window no longer shows, held at the values
/// that suit private trackers. Written at every launch, since nothing in
/// the app can change them back.
enum FixedSettings {
    @MainActor
    static func apply() {
        // Clear any leftover interface binding and reset reannounce-on-address-change
        // once per profile so upgrades from builds with TUN binding return to stock defaults.
        QBTConnectionSettings.migrateToStockNetworking()
        // Removed torrents' files go to the Trash, where they can be restored.
        if QBTAdvancedSettings.torrentContentRemoveOption != 1 { QBTAdvancedSettings.torrentContentRemoveOption = 1 }
        if QBTAdvancedSettings.recheckTorrentsOnCompletion { QBTAdvancedSettings.recheckTorrentsOnCompletion = false }
        // The core runs in the background and can be stopped from the Dock
        // or by logging out: saving often limits rechecks after an
        // unexpected end. The core's default is an hour.
        if QBTAdvancedSettings.saveResumeDataInterval != 10 { QBTAdvancedSettings.saveResumeDataInterval = 10 }
        // Without their sections, a proxy, an IP filter or banned addresses
        // could not be turned off.
        if QBTSettings.proxyType != 0 { QBTSettings.proxyType = 0 }
        if QBTConnectionSettings.ipFilteringEnabled { QBTConnectionSettings.ipFilteringEnabled = false }
        if !QBTConnectionSettings.bannedIPs.isEmpty { QBTConnectionSettings.bannedIPs = [] }
        // RSS is archived: no feeds are fetched and no rules download.
        QBTRSS.turnOff()
        // Watched folders are gone: .torrent files are added by hand or
        // from a browser extension.
        QBTDownloadSettings.removeWatchedFolders()
        // Extensions sign in with the API key; without a login on this Mac,
        // any app here could control Quiltbit.
        if QBTSettings.webUIBypassLocalhostAuth {
            QBTSettings.webUIBypassLocalhostAuth = false
            QBTSettings.applyWebUI()
        }
    }
}

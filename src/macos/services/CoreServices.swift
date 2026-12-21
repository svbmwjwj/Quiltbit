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

import Foundation
import QBTBridge

/// The services that keep the session safe while it runs: the disk space
/// guard, the drive monitor, storage tuning, move progress and the tracker
/// history. They need the core, not a window, so that the process that hosts
/// the core can run them whether or not the app is open.
public enum CoreServices {
    /// Starts them, once the core's session exists. `onLowSpace` is told the
    /// drive and its free space when downloads stop for lack of room.
    @MainActor
    public static func start(onLowSpace: @escaping (_ volumeName: String, _ freeSpace: Int64) -> Void) {
        DriveMonitor.shared.start()
        SpaceGuard.shared.onLowSpace = onLowSpace
        SpaceGuard.shared.start()
        StorageTuning.shared.refresh()
        TrackerHistory.shared.start()
    }

    /// Lets an app connected to this process, the background core, see the
    /// services and reach them: called once, after start().
    @MainActor
    public static func publish() {
        QBTServiceHub.stateProvider = {
            MainActor.assumeIsolated { state() }
        }
        QBTServiceHub.recheckSpaceHandler = {
            MainActor.assumeIsolated { SpaceGuard.shared.check() }
        }
        QBTServiceHub.storageRefreshHandler = {
            MainActor.assumeIsolated { StorageTuning.shared.refresh() }
        }
        CoreTorrents.shared.addListener {
            QBTServiceHub.notifyChange()
        }
    }

    @MainActor
    private static func state() -> QBTServiceState {
        QBTServiceState(
            waitingForDrive: Array(DriveMonitor.shared.waiting.keys),
            waitingForSpace: SpaceGuard.shared.waitingTorrentIDs,
            moves: MoveMonitor.shared.statusesForApp,
            spaceNeeds: SpaceGuard.shared.needsByVolume.mapValues { NSNumber(value: $0) },
            storageNeedsRestart: StorageTuning.shared.needsRestart)
    }
}

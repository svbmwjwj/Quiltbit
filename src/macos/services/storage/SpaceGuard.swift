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
import Observation
import QBTBridge

/// Stops the downloads on a drive that is running out of space, and starts
/// them again when there is room. The core has no such guard: a full drive
/// only gives I/O errors, and a full startup disk slows the whole Mac.
///
/// A drive is low when its free space, less what the downloads on it still
/// have to write, falls below the minimum free space. Seeding torrents only
/// read, and keep going.
@MainActor
@Observable
public final class SpaceGuard {
    public static let shared = SpaceGuard()

    /// The free space downloads leave on each drive.
    public var minimumFreeSpace = QBTDownloadSettings.minimumFreeSpace {
        didSet {
            QBTDownloadSettings.minimumFreeSpace = minimumFreeSpace
            check()
        }
    }

    /// The torrents this guard stopped, by torrent ID. Kept in the profile
    /// across launches, so that torrents the user stopped stay stopped.
    public private(set) var stopped: Set<String> {
        didSet { QBTDownloadSettings.torrentsStoppedForSpace = stopped.sorted() }
    }

    public struct Shortfall {
        public let volumeName: String
        public let freeSpace: Int64
        /// What the other downloads on the drive still have to write.
        public let otherDownloads: Int64
        /// The bytes missing to keep the minimum free space.
        public let missing: Int64
    }

    /// Told the drive and its free space when downloads stop for lack of room.
    @ObservationIgnored var onLowSpace: ((_ volumeName: String, _ freeSpace: Int64) -> Void)?

    /// Spare room needed before torrents start again, so that they don't
    /// stop and start over and over.
    private var restartMargin: Int64 { min(1_000_000_000, minimumFreeSpace / 10) }
    private static let interval: TimeInterval = 10

    @ObservationIgnored private var timer: Timer?
    /// What the downloads on each drive still have to write, as of the last check.
    @ObservationIgnored private var needs: [URL: Int64] = [:]
    /// Whether free space is being read for a check, and whether another
    /// check was asked for meanwhile.
    @ObservationIgnored private var isChecking = false
    @ObservationIgnored private var checkAgain = false

    private init() {
        stopped = Set(QBTDownloadSettings.torrentsStoppedForSpace)
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { _ in
            MainActor.assumeIsolated { SpaceGuard.shared.check() }
        }
    }

    /// Whether the torrent is stopped and waits for space.
    public func isWaiting(_ torrent: QBTTorrent) -> Bool {
        if QBTRemote.isActive {
            return CoreTorrents.shared.remoteWaitingForSpace.contains(torrent.torrentID)
        }
        return torrent.state.isStopped && stopped.contains(torrent.torrentID)
    }

    /// The torrents stopped for space and still stopped, for the app.
    var waitingTorrentIDs: [String] {
        CoreTorrents.shared.torrents.filter { isWaiting($0) }.map(\.torrentID)
    }

    /// What the downloads on each drive still have to write, by volume URL.
    var needsByVolume: [String: Int64] {
        Dictionary(uniqueKeysWithValues: needs.map { ($0.key.absoluteString, $0.value) })
    }

    /// The space missing to download `bytes` more to `path`, together with
    /// the downloads already on its drive; nil when it fits or the drive is
    /// not connected.
    public func shortfall(adding bytes: Int64, atPath path: String) -> Shortfall? {
        guard let space = Volumes.freeSpace(forPath: path) else { return nil }
        let others = QBTRemote.isActive
            ? CoreTorrents.shared.remoteState.spaceNeeds[space.volume.absoluteString]?.int64Value ?? 0
            : needs[space.volume] ?? 0
        let missing = minimumFreeSpace + others + bytes - space.bytes
        guard missing > 0 else { return nil }
        return Shortfall(volumeName: space.name, freeSpace: space.bytes, otherDownloads: others, missing: missing)
    }

    func check() {
        guard !QBTRemote.isActive else {
            // The background core's guard reads the new minimum.
            QBTServiceHub.recheckSpace()
            return
        }
        let core = CoreTorrents.shared
        guard core.isRestored, !core.isShutDown else { return }
        guard !isChecking else {
            checkAgain = true
            return
        }
        // Reading free space can take seconds: macOS asks a daemon for the
        // space it can purge, and a sleeping drive has to spin up first.
        // On the main thread that froze the app, so it is read on a
        // background thread and the guard acts on the answer.
        let paths = Set(downloads(stopped: currentlyStopped(in: core)).map(\.storagePath))
        isChecking = true
        Task.detached(priority: .utility) {
            var spaces: [String: FreeSpace] = [:]
            for path in paths {
                // Not connected: DriveMonitor looks after it.
                if let space = Volumes.freeSpace(forPath: path) { spaces[path] = space }
            }
            await SpaceGuard.shared.finishCheck(spaces: spaces)
        }
    }

    private typealias FreeSpace = (volume: URL, name: String, bytes: Int64)

    /// Forgets the torrents that were removed, or that the user started.
    private func currentlyStopped(in core: CoreTorrents) -> Set<String> {
        stopped.intersection(core.torrents.filter(\.state.isStopped).map(\.torrentID))
    }

    /// The downloads the guard looks after: running, or stopped by it.
    private func downloads(stopped: Set<String>) -> [QBTTorrent] {
        CoreTorrents.shared.torrents.filter { torrent in
            torrent.state.isDownloading && !DriveMonitor.shared.isWaiting(torrent.torrentID)
                && (stopped.contains(torrent.torrentID) || !torrent.state.isStopped)
        }
    }

    private func finishCheck(spaces: [String: FreeSpace]) {
        isChecking = false
        // The core may have started shutting down while the space was read.
        if !QBTRemote.isActive, CoreTorrents.shared.isRestored, !CoreTorrents.shared.isShutDown {
            act(on: spaces)
        }
        if checkAgain {
            checkAgain = false
            check()
        }
    }

    private func act(on spaces: [String: FreeSpace]) {
        let core = CoreTorrents.shared
        var stopped = currentlyStopped(in: core)

        struct Drive {
            let name: String
            let freeSpace: Int64
            var running: [QBTTorrent] = []
            var waiting: [QBTTorrent] = []
        }
        var drives: [URL: Drive] = [:]
        var volumes: [String: URL] = [:]
        for torrent in downloads(stopped: stopped) {
            let isWaiting = stopped.contains(torrent.torrentID)
            let volume: URL
            if let known = volumes[torrent.storagePath] {
                volume = known
            } else {
                // Not connected, or added since the space was read.
                guard let space = spaces[torrent.storagePath] else { continue }
                volume = space.volume
                volumes[torrent.storagePath] = volume
                if drives[volume] == nil { drives[volume] = Drive(name: space.name, freeSpace: space.bytes) }
            }
            if isWaiting {
                drives[volume]?.waiting.append(torrent)
            } else {
                drives[volume]?.running.append(torrent)
            }
        }

        var toStop = Set<String>()
        var toStart = Set<String>()
        var needs: [URL: Int64] = [:]
        for (volume, drive) in drives {
            let room = drive.freeSpace - minimumFreeSpace
            // The downloads closest to finishing keep going, as long as
            // they fit; the others stop.
            var used: Int64 = 0
            var stoppedHere = false
            for torrent in drive.running.sorted(by: { $0.amountLeft < $1.amountLeft }) {
                if used + torrent.amountLeft <= room {
                    used += torrent.amountLeft
                } else {
                    toStop.insert(torrent.torrentID)
                    stoppedHere = true
                }
            }
            for torrent in drive.waiting.sorted(by: { $0.amountLeft < $1.amountLeft })
            where used + torrent.amountLeft <= room - restartMargin {
                used += torrent.amountLeft
                toStart.insert(torrent.torrentID)
            }
            needs[volume] = (drive.running + drive.waiting).reduce(0) { $0 + $1.amountLeft }
            if stoppedHere {
                onLowSpace?(drive.name, drive.freeSpace)
            }
        }
        self.needs = needs
        stopped.subtract(toStart)
        stopped.formUnion(toStop)
        if stopped != self.stopped { self.stopped = stopped }
        if !toStop.isEmpty { core.stop(toStop) }
        if !toStart.isEmpty { core.start(toStart) }
    }
}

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
import Observation
import QBTBridge

/// Stops the torrents on a drive when it is ejected or unplugged, and starts
/// them again when the same drive comes back. The core only marks such
/// torrents as errored or missing files and waits for the user.
@MainActor
@Observable
public final class DriveMonitor {
    public static let shared = DriveMonitor()

    /// The torrents waiting for their drive, by torrent ID, with the mount
    /// point they wait for. Kept across launches, so that torrents the user
    /// stopped stay stopped.
    public private(set) var waiting: [String: Mount] {
        didSet { save() }
    }

    public struct Mount: Codable, Equatable {
        public let path: String
        /// Nil when the drive was already gone at launch.
        public let uuid: String?
        /// Whether the torrent was stopped already and stays so when the
        /// drive comes back. Nil in entries saved before this was recorded.
        public let isStopped: Bool?
    }

    /// The last known UUID of each mount point, still known after unmounting.
    @ObservationIgnored private var uuids: [String: String] = [:]
    private static let key = "Storage/TorrentsWaitingForDrives"

    private init() {
        let data = UserDefaults.standard.data(forKey: Self.key)
        waiting = data.flatMap { try? JSONDecoder().decode([String: Mount].self, from: $0) } ?? [:]
    }

    func start() {
        readMountedVolumes()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willUnmountNotification, NSWorkspace.didUnmountNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { notification in
                let url = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
                MainActor.assumeIsolated { DriveMonitor.shared.volumeWentAway(url) }
            }
        }
        center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { DriveMonitor.shared.volumeCameBack() }
        }
    }

    /// Called after each refresh of the torrent list. Catches the torrents
    /// the core marked before this monitor could stop them, and those whose
    /// drive was missing at launch.
    func update(torrents: [QBTTorrent]) {
        let ids = Set(torrents.map(\.torrentID))
        var waiting = waiting.filter { ids.contains($0.key) }
        for torrent in torrents where torrent.state.isErrored && waiting[torrent.torrentID] == nil {
            guard let path = mountPoint(of: torrent.savePath), !isMounted(path) else { continue }
            waiting[torrent.torrentID] = Mount(path: path, uuid: uuids[path], isStopped: torrent.isStopped)
        }
        if waiting != self.waiting { self.waiting = waiting }
    }

    public func isWaiting(_ id: String) -> Bool {
        QBTRemote.isActive ? CoreTorrents.shared.remoteWaitingForDrive.contains(id) : waiting[id] != nil
    }

    private func volumeWentAway(_ url: URL?) {
        guard let path = url?.standardizedFileURL.path else { return }
        let core = CoreTorrents.shared
        let affected = core.torrents.filter { mountPoint(of: $0.savePath) == path && waiting[$0.torrentID] == nil }
        let running = affected.filter { !$0.state.isStopped }
        for torrent in running {
            waiting[torrent.torrentID] = Mount(path: path, uuid: uuids[path], isStopped: false)
        }
        if !running.isEmpty { core.stop(Set(running.map(\.torrentID))) }
        StorageTuning.shared.refresh()
    }

    private func volumeCameBack() {
        readMountedVolumes()
        StorageTuning.shared.refresh()
        let back = waiting.filter { _, mount in
            // The same drive, at the same place: a drive mounted as
            // "/Volumes/Name 1" is not where the torrents look.
            isMounted(mount.path) && (mount.uuid == nil || mount.uuid == uuids[mount.path])
        }
        guard !back.isEmpty else { return }
        waiting = waiting.filter { back[$0.key] == nil }
        // Starting clears the error, or reloads a torrent with missing files.
        CoreTorrents.shared.start(Set(back.keys))
        // Those that were stopped are only reloaded, so that they no longer
        // count as missing files and can be started again.
        let stopped = back.filter { $0.value.isStopped == true }
        if !stopped.isEmpty { CoreTorrents.shared.stop(Set(stopped.keys)) }
    }

    private func readMountedVolumes() {
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeUUIDStringKey], options: [.skipHiddenVolumes]) ?? []
        for url in urls {
            if let uuid = try? url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString {
                uuids[url.standardizedFileURL.path] = uuid
            }
        }
    }

    /// The mount point of a path on a drive other than the startup disk,
    /// such as /Volumes/Name; nil for the startup disk.
    private func mountPoint(of path: String) -> String? {
        let components = URL(fileURLWithPath: path).standardizedFileURL.pathComponents
        guard components.count >= 3, components[1] == "Volumes" else { return nil }
        return "/Volumes/\(components[2])"
    }

    private func isMounted(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(waiting), forKey: Self.key)
    }
}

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

import Observation
import QBTBridge

/// Tunes the disk settings, which replace the Qt UI's advanced disk options,
/// for the slowest drive that torrents are saved on. The settings apply to
/// the whole session, so one hard drive slows the tuning for all of them.
@MainActor
@Observable
public final class StorageTuning {
    public static let shared = StorageTuning()

    /// The volume of the default save folder, or nil when it isn't mounted.
    public private(set) var defaultVolume: VolumeInfo?
    /// The drives that torrents and the save folders are on, the ones with
    /// the most torrents first.
    public private(set) var drives: [DriveUsage] = []
    /// The kind the settings are tuned for.
    public private(set) var kind = StorageKind.solidState
    /// The disk IO type changed, which the session only picks up when it
    /// starts.
    public private(set) var needsRestart = false

    @ObservationIgnored private let launchDiskIOType = QBTAdvancedSettings.diskIOType
    @ObservationIgnored private var torrentCounts: [String: Int] = [:]
    @ObservationIgnored private var wasRestored = false
    @ObservationIgnored private var volumes: [String: VolumeInfo] = [:]

    /// Called with each torrent's save folder whenever the list changes.
    func update(torrentSavePaths paths: [String]) {
        if QBTRemote.isActive {
            // The core's answer changes as it restores its torrents, even
            // when the save folders seen here don't.
            needsRestart = CoreTorrents.shared.remoteState.storageNeedsRestart
        }
        var counts: [String: Int] = [:]
        for path in paths { counts[path, default: 0] += 1 }
        let isRestored = CoreTorrents.shared.isRestored
        guard counts != torrentCounts || isRestored != wasRestored else { return }
        torrentCounts = counts
        wasRestored = isRestored
        apply()
    }

    /// Looks at the drives again, after a save folder changed or a volume
    /// was mounted or unmounted.
    public func refresh() {
        volumes = [:]
        apply()
        if QBTRemote.isActive {
            // The background core tunes; this only shows the drives.
            QBTServiceHub.refreshStorage()
        }
    }

    private func apply() {
        defaultVolume = Volumes.info(forPath: QBTSettings.savePath)
        var counts = torrentCounts
        counts[QBTSettings.savePath, default: 0] += 0
        if QBTSettings.downloadPathEnabled { counts[QBTSettings.downloadPath, default: 0] += 0 }
        var usages: [String: DriveUsage] = [:]
        for (path, count) in counts {
            let volume = volume(ofPath: path)
            // Volumes that aren't mounted are listed by name, if the path
            // says it, but have no say in the tuning until they come back.
            guard let key = volume?.url.path ?? DriveUsage.unmountedName(ofPath: path) else { continue }
            let name = volume?.name ?? key
            let previous = usages[key]?.torrentCount ?? 0
            usages[key] = DriveUsage(id: key, name: name, volume: volume, torrentCount: previous + count)
        }
        drives = usages.values.sorted {
            $0.torrentCount != $1.torrentCount
                ? $0.torrentCount > $1.torrentCount
                : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        kind = drives.compactMap(\.volume?.kind).max() ?? defaultVolume?.kind ?? .solidState
        if QBTRemote.isActive {
            needsRestart = CoreTorrents.shared.remoteState.storageNeedsRestart
            return
        }
        // Until the torrents are restored, the drives they are on are not
        // all known yet, and the settings would be tuned for the wrong one.
        if CoreTorrents.shared.isRestored {
            write(Preset(kind))
        }
        needsRestart = QBTAdvancedSettings.diskIOType != launchDiskIOType
    }

    private func volume(ofPath path: String) -> VolumeInfo? {
        if let volume = volumes[path] { return volume }
        let volume = Volumes.info(forPath: path)
        if let volume { volumes[path] = volume }
        return volume
    }

    private func write(_ preset: Preset) {
        typealias Settings = QBTAdvancedSettings
        if Settings.usesLibtorrent2 {
            change(Settings.diskIOType, to: preset.diskIOType) { Settings.diskIOType = $0 }
            change(Settings.hashingThreads, to: 1) { Settings.hashingThreads = $0 }
        }
        change(Settings.asyncIOThreads, to: preset.asyncIOThreads) { Settings.asyncIOThreads = $0 }
        change(Settings.diskIOReadMode, to: 1) { Settings.diskIOReadMode = $0 }
        change(Settings.diskIOWriteMode, to: Settings.usesLibtorrent2 ? preset.diskIOWriteMode : 1) { Settings.diskIOWriteMode = $0 }
        // Preallocation takes the space before the space guard can stop a
        // download, and macOS may allocate only part of what is asked for.
        if QBTSettings.preallocationEnabled { QBTSettings.preallocationEnabled = false }
    }

    /// Writes only changes, since each write makes the session apply its
    /// settings again.
    private func change(_ current: Int32, to value: Int32, _ write: (Int32) -> Void) {
        if current != value { write(value) }
    }

    /// The values for each kind. The solid-state ones are the core's
    /// defaults; the others are a first guess until measured on real drives.
    private struct Preset {
        // BitTorrent::DiskIOType: 0 default (memory mapped files),
        // 3 simple pread/pwrite.
        let diskIOType: Int32
        let asyncIOThreads: Int32
        // 1 enable OS cache, 2 write-through.
        let diskIOWriteMode: Int32

        init(_ kind: StorageKind) {
            switch kind {
            case .solidState:
                diskIOType = 0
                asyncIOThreads = 10
                diskIOWriteMode = 1
            case .rotational:
                // Memory mapped files read far more than they upload from a
                // hard drive, and fewer threads seek less.
                diskIOType = 3
                asyncIOThreads = 4
                diskIOWriteMode = 1
            case .network:
                // Memory mapped files are the riskiest on network file
                // systems; write-through keeps writes from piling up.
                diskIOType = 3
                asyncIOThreads = 4
                diskIOWriteMode = 2
            }
        }
    }
}

/// A drive in use, and how many torrents are saved on it.
public struct DriveUsage: Identifiable, Equatable, Sendable {
    /// The volume's mount point, or its name when it isn't mounted.
    public let id: String
    public let name: String
    /// Nil when the drive isn't mounted.
    public let volume: VolumeInfo?
    public let torrentCount: Int

    /// The volume name in a path under /Volumes, for a volume that isn't
    /// mounted.
    static func unmountedName(ofPath path: String) -> String? {
        let components = URL(fileURLWithPath: path).standardizedFileURL.pathComponents
        return components.count >= 3 && components[1] == "Volumes" ? components[2] : nil
    }
}

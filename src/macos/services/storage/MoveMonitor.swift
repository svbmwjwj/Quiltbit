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

import Darwin
import Foundation
import QBTBridge

/// Where a torrent's storage move stands.
public enum MoveStatus: Hashable, Sendable {
    /// Behind other moves; the core moves one torrent at a time across
    /// volumes. A move within a volume never waits.
    case waiting(ahead: Int)
    /// Running. Nil until the first measurement.
    case moving(MoveProgress?)
}

public struct MoveProgress: Hashable, Sendable {
    public let done: Int64
    public let total: Int64
    /// Bytes per second; 0 until known.
    public let speed: Int64

    public var fraction: Double { total > 0 ? min(Double(done) / Double(total), 1) : 0 }

    /// Seconds left, or -1 when unknown.
    public var eta: Int64 { speed > 0 ? (max(total - done, 0) + speed - 1) / speed : -1 }
}

/// Measures the running storage move. libtorrent reports a move only when
/// it ends. Across volumes it copies each file to its final name, and
/// deletes the sources only once all are copied (`move_storage()` in
/// libtorrent's `storage_utils.cpp`), so the bytes already at the target
/// tell how far it got. A move within a volume renames and ends at once;
/// the core runs it beside the queue, so it is not measured.
@MainActor
public final class MoveMonitor {
    public static let shared = MoveMonitor()

    /// By torrent ID.
    public var statuses: [String: MoveStatus] {
        QBTRemote.isActive ? Self.statuses(fromCore: CoreTorrents.shared.remoteState.moves) : localStatuses
    }
    private var localStatuses: [String: MoveStatus] = [:]

    /// For the app: the queue position, then, once measured, bytes done,
    /// bytes in all and speed.
    var statusesForApp: [String: [NSNumber]] {
        localStatuses.mapValues { status in
            switch status {
            case .waiting(let ahead):
                [NSNumber(value: ahead)]
            case .moving(let progress):
                progress.map { [0, NSNumber(value: $0.done), NSNumber(value: $0.total), NSNumber(value: $0.speed)] } ?? [0]
            }
        }
    }

    private static func statuses(fromCore moves: [String: [NSNumber]]) -> [String: MoveStatus] {
        moves.compactMapValues { values in
            guard let position = values.first?.intValue else { return nil }
            if position > 0 { return .waiting(ahead: position) }
            guard values.count == 4 else { return .moving(nil) }
            return .moving(MoveProgress(done: values[1].int64Value, total: values[2].int64Value, speed: values[3].int64Value))
        }
    }

    private var timer: Timer?
    private var isMeasuring = false
    private var measured: (torrentID: String, target: String, done: Int64, time: ContinuousClock.Instant)?
    private var progress: MoveProgress?

    private init() {}

    /// Called after each refresh of the torrent list.
    func update(torrents: [QBTTorrent]) {
        guard torrents.contains(where: { $0.state == .moving }) else {
            stop()
            return
        }
        let jobs = QBTMoveQueue.jobs
        var statuses: [String: MoveStatus] = [:]
        for job in jobs.reversed() {
            // A torrent can have more than one job; show the first.
            statuses[job.torrentID] = job.position == 0 ? .moving(nil) : .waiting(ahead: job.position)
        }
        if let active = jobs.first(where: { !$0.withinVolume }), let measured, measured.torrentID == active.torrentID, measured.target == active.targetPath {
            statuses[active.torrentID] = .moving(progress)
        }
        localStatuses = statuses
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                MainActor.assumeIsolated { MoveMonitor.shared.measure() }
            }
        }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        localStatuses = [:]
        measured = nil
        progress = nil
    }

    private func measure() {
        guard !isMeasuring, let job = QBTMoveQueue.jobs.first(where: { !$0.withinVolume }) else { return }
        isMeasuring = true
        Task {
            let (done, total) = await Task.detached(priority: .utility) { Self.bytes(of: job) }.value
            isMeasuring = false
            record(job: job, done: done, total: total)
            CoreTorrents.shared.refresh()
        }
    }

    private func record(job: QBTMoveJob, done: Int64, total: Int64) {
        let now = ContinuousClock.now
        var speed: Int64 = 0
        if let measured, measured.torrentID == job.torrentID, measured.target == job.targetPath {
            let seconds = (now - measured.time) / .seconds(1)
            let current = seconds > 0 ? Double(max(done - measured.done, 0)) / seconds : 0
            // Smooth it: copies to a hard drive come in bursts.
            let previous = Double(progress?.speed ?? 0)
            speed = Int64(previous > 0 ? previous * 0.7 + current * 0.3 : current)
        }
        measured = (job.torrentID, job.targetPath, done, now)
        progress = MoveProgress(done: done, total: total, speed: speed)
    }

    /// The bytes of the torrent's own files at the target, against those
    /// at the source. Neither the size nor the allocated blocks alone tell:
    /// `fcopyfile()` allocates the whole file first and the size grows,
    /// while for a sparse file libtorrent sets the full size first and the
    /// blocks grow. The smaller of the two follows the data in both cases.
    private nonisolated static func bytes(of job: QBTMoveJob) -> (done: Int64, total: Int64) {
        var done: Int64 = 0
        var total: Int64 = 0
        for file in job.filePaths {
            let source = copied((job.sourcePath as NSString).appendingPathComponent(file))
            let target = copied((job.targetPath as NSString).appendingPathComponent(file))
            if let source {
                total += source
                done += min(target ?? 0, source)
            } else if let target {
                // Renamed, or copied and the source already removed.
                total += target
                done += target
            }
        }
        return (done, total)
    }

    private nonisolated static func copied(_ path: String) -> Int64? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        return min(Int64(info.st_size), Int64(info.st_blocks) * 512)
    }
}

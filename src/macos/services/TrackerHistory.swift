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

/// What the history holds for the app: the totals of removed torrents and
/// the bytes moved each day, by tracker host. Hosts are empty for torrents
/// that never named a tracker.
public struct TrackerHistorySnapshot: Codable, Sendable {
    public struct Totals: Codable, Sendable {
        public var uploaded: Int64 = 0
        public var downloaded: Int64 = 0
        /// Removed torrents only; 0 in daily entries.
        public var torrents: Int = 0

        public init(uploaded: Int64 = 0, downloaded: Int64 = 0, torrents: Int = 0) {
            self.uploaded = uploaded
            self.downloaded = downloaded
            self.torrents = torrents
        }
    }

    /// When recording began.
    public var since: Date?
    /// By host: what the removed torrents had moved over their whole life.
    public var removed: [String: Totals] = [:]
    /// By local day, as "yyyy-MM-dd", then by host: what moved that day.
    public var days: [String: [String: Totals]] = [:]

    public init() {}

    /// Decodes what QBTServiceHub.trackerHistory hands the app.
    public static func decode(_ data: Data) -> TrackerHistorySnapshot? {
        try? JSONDecoder().decode(TrackerHistorySnapshot.self, from: data)
    }

    /// The key of `date` in `days`.
    public static func dayKey(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

/// Records, in the process that hosts the core, what each tracker's torrents
/// upload and download: every refresh it adds what each torrent moved since
/// the last one to that day's entry for the torrent's tracker, and when a
/// torrent goes away it keeps the torrent's totals. Bytes a torrent carried
/// when first seen, such as from another client, count for its totals but
/// for no day.
///
/// The file is written whole and atomically, so the counts and the totals
/// they were taken from are always saved together: after a crash the
/// bytes moved since the last save are counted once, on the next refresh.
@MainActor
public final class TrackerHistory {
    public static let shared = TrackerHistory()

    /// What a torrent had moved at the last refresh, and its tracker.
    private struct Baseline: Codable {
        var host: String
        var uploaded: Int64
        var downloaded: Int64
    }

    private struct Record: Codable {
        var version = 1
        var snapshot = TrackerHistorySnapshot()
        /// By torrent ID.
        var torrents: [String: Baseline] = [:]
    }

    private static let fileName = "tracker-history.json"
    private static let saveInterval: TimeInterval = 60 * 60

    private var record = Record()
    private var fileURL: URL?
    private var isDirty = false
    private var timer: Timer?

    private init() {}

    /// Loads the history and starts recording. Called once, before the
    /// first refresh.
    public func start() {
        guard fileURL == nil else { return }
        let folder = URL(fileURLWithPath: QBTServiceHub.dataFolderPath, isDirectory: true)
        let url = folder.appendingPathComponent(Self.fileName)
        fileURL = url
        if let data = try? Data(contentsOf: url) {
            if let loaded = try? JSONDecoder().decode(Record.self, from: data) {
                record = loaded
            } else {
                // Kept aside rather than overwritten, in case it can be mended.
                try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("bad"))
            }
        }
        if record.snapshot.since == nil {
            record.snapshot.since = Date()
            isDirty = true
        }
        timer = Timer.scheduledTimer(withTimeInterval: Self.saveInterval, repeats: true) { _ in
            MainActor.assumeIsolated { TrackerHistory.shared.save() }
        }
        CoreTorrents.shared.addListener { [weak self] in
            guard let self else { return }
            update(torrents: CoreTorrents.shared.torrents, isRestored: CoreTorrents.shared.isRestored)
        }
        // Here rather than in CoreServices.publish(), so that an app that
        // hosts the core itself reads it the same way.
        QBTServiceHub.trackerHistoryProvider = {
            MainActor.assumeIsolated { TrackerHistory.shared.encodedSnapshot() }
        }
        QBTServiceHub.willQuitHandler = {
            MainActor.assumeIsolated { TrackerHistory.shared.save() }
        }
        QBTServiceHub.saveHandler = {
            MainActor.assumeIsolated { TrackerHistory.shared.save() }
        }
    }

    /// The history as the app reads it, encoded.
    func encodedSnapshot() -> Data {
        (try? JSONEncoder().encode(record.snapshot)) ?? Data()
    }

    private func update(torrents: [QBTTorrent], isRestored: Bool) {
        let day = TrackerHistorySnapshot.dayKey(Date())
        var present = Set<String>()
        present.reserveCapacity(torrents.count)
        for torrent in torrents {
            let id = torrent.torrentID
            present.insert(id)
            let host = Self.host(of: torrent.tracker)
            guard var baseline = record.torrents[id] else {
                record.torrents[id] = Baseline(host: host, uploaded: torrent.uploaded, downloaded: torrent.downloaded)
                isDirty = true
                continue
            }
            let uploaded = torrent.uploaded - baseline.uploaded
            let downloaded = torrent.downloaded - baseline.downloaded
            let hostChanged = !host.isEmpty && host != baseline.host
            guard uploaded != 0 || downloaded != 0 || hostChanged else { continue }
            // Smaller totals mean the core lost bytes it had counted, as
            // after a crash: counted from the new totals on.
            if uploaded > 0 || downloaded > 0 {
                record.snapshot.days[day, default: [:]][baseline.host, default: .init()].uploaded += max(uploaded, 0)
                record.snapshot.days[day, default: [:]][baseline.host, default: .init()].downloaded += max(downloaded, 0)
            }
            // The tracker a torrent last named: stopped torrents name none.
            if hostChanged { baseline.host = host }
            baseline.uploaded = torrent.uploaded
            baseline.downloaded = torrent.downloaded
            record.torrents[id] = baseline
            isDirty = true
        }
        // While the core restores torrents, those not yet restored are missing.
        guard isRestored, record.torrents.count > present.count else { return }
        var removedAny = false
        for (id, baseline) in record.torrents where !present.contains(id) {
            var totals = record.snapshot.removed[baseline.host, default: .init()]
            totals.uploaded += baseline.uploaded
            totals.downloaded += baseline.downloaded
            totals.torrents += 1
            record.snapshot.removed[baseline.host] = totals
            record.torrents[id] = nil
            removedAny = true
        }
        if removedAny {
            isDirty = true
            save()
        }
    }

    /// As TorrentItem.trackerHost in the app.
    private static func host(of tracker: String) -> String {
        URL(string: tracker)?.host() ?? tracker
    }

    /// Writes the history if it changed since the last write.
    public func save() {
        guard isDirty, let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(record).write(to: fileURL, options: .atomic)
            isDirty = false
        } catch {
            NSLog("Quiltbit: could not save the tracker history: %@", error.localizedDescription)
        }
    }
}

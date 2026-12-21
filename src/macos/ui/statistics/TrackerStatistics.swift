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
import QuiltbitServices

/// The torrents of one tracker host, added up: what the torrents in the
/// client now and those removed from it have uploaded and downloaded over
/// their whole life.
struct TrackerStatistics: Identifiable {
    /// Empty for torrents without a tracker.
    let host: String
    /// The torrents in the client now.
    let torrentCount: Int
    let removedCount: Int
    let size: Int64
    let uploaded: Int64
    let downloaded: Int64

    var id: String { host }

    /// Uploaded over downloaded: infinite for torrents that were only
    /// seeded, and 0 when nothing moved at all.
    var ratio: Double {
        if downloaded > 0 { return Double(uploaded) / Double(downloaded) }
        return uploaded > 0 ? .infinity : 0
    }

    /// One entry for each tracker host of `torrents` and of `removed`.
    static func grouped(_ torrents: [TorrentItem], removed: [String: TrackerHistorySnapshot.Totals]) -> [TrackerStatistics] {
        let byHost = Dictionary(grouping: torrents, by: \.trackerHost)
        return Set(byHost.keys).union(removed.keys).map { host in
            let torrents = byHost[host] ?? []
            let removed = removed[host] ?? .init()
            return TrackerStatistics(
                host: host,
                torrentCount: torrents.count,
                removedCount: removed.torrents,
                size: torrents.reduce(0) { $0 + $1.size },
                uploaded: torrents.reduce(removed.uploaded) { $0 + $1.uploaded },
                downloaded: torrents.reduce(removed.downloaded) { $0 + $1.downloaded }
            )
        }
    }
}

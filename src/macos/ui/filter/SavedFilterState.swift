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

private struct PersistedFilter: Codable, Sendable {
    var status: String?
    var categories: [String]?
    var includeUncategorized: Bool?
    var tags: [String]?
    var includeUntagged: Bool?
    var tracker: String?
}

extension TrackerFilter {
    fileprivate var savedText: String {
        switch self {
        case .trackerError: "trackerError"
        case .unreachable: "unreachable"
        case .trackerless: "trackerless"
        case .host(let host): "host:\(host)"
        }
    }

    fileprivate init?(savedText text: String) {
        switch text {
        case "trackerError": self = .trackerError
        case "unreachable": self = .unreachable
        case "trackerless": self = .trackerless
        default:
            guard text.hasPrefix("host:") else { return nil }
            let host = String(text.dropFirst("host:".count))
            guard !host.isEmpty else { return nil }
            self = .host(host)
        }
    }
}

/// How the toolbar's filter and the list's sort are saved in the UI
/// settings, so that they survive a relaunch. The search text is not saved.
extension ListFilter {
    private static let defaultsKey = "MainWindow/ListFilter"

    /// The saved filter, or All.
    static func restored() -> ListFilter {
        guard let text = UserDefaults.standard.string(forKey: defaultsKey) else { return .all }
        return ListFilter(savedText: text) ?? .all
    }

    func save() {
        UserDefaults.standard.set(savedText, forKey: Self.defaultsKey)
    }

    private var savedText: String {
        let payload = PersistedFilter(
            status: status == .all ? nil : status.rawValue,
            categories: categories.isEmpty ? nil : categories.sorted(),
            includeUncategorized: includeUncategorized ? true : nil,
            tags: tags.isEmpty ? nil : tags.sorted(),
            includeUntagged: includeUntagged ? true : nil,
            tracker: tracker?.savedText
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(payload),
              let json = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return json
    }

    private init?(savedText text: String) {
        if text.hasPrefix("{") {
            guard let data = text.data(using: .utf8),
                  let payload = try? JSONDecoder().decode(PersistedFilter.self, from: data) else {
                return nil
            }
            self.init(
                status: payload.status.flatMap(StatusFilter.init(rawValue:)) ?? .all,
                categories: Set((payload.categories ?? []).filter { !$0.isEmpty }),
                includeUncategorized: payload.includeUncategorized ?? false,
                tags: Set((payload.tags ?? []).filter { !$0.isEmpty }),
                includeUntagged: payload.includeUntagged ?? false,
                tracker: payload.tracker.flatMap(TrackerFilter.init(savedText:))
            )
            return
        }
        self.init(legacyText: text)
    }

    private init?(legacyText text: String) {
        let parts = text.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let value = parts.count == 2 ? String(parts[1]) : ""
        switch parts[0] {
        case "status":
            guard let filter = StatusFilter(rawValue: value) else { return nil }
            self = .status(filter)
        case "allCategories", "allTags", "allTrackers":
            self = .all
        case "uncategorized":
            self = .uncategorized
        case "category":
            guard !value.isEmpty else { return nil }
            self = .category(value)
        case "untagged":
            self = .untagged
        case "tag":
            guard !value.isEmpty else { return nil }
            self = .tag(value)
        case "trackerError":
            self = .tracker(.trackerError)
        case "unreachable":
            self = .tracker(.unreachable)
        case "trackerless":
            self = .tracker(.trackerless)
        case "host":
            guard !value.isEmpty else { return nil }
            self = .tracker(.host(value))
        case "tracker":
            if let tracker = TrackerFilter(savedText: value) {
                self = .tracker(tracker)
            } else if !value.isEmpty {
                self = .tracker(.host(value))
            } else {
                return nil
            }
        default:
            return nil
        }
    }

    /// Prunes removed category/tag names and missing tracker hosts while keeping
    /// surviving selections and other active dimensions intact.
    func validated(categories: [String], tags: [String], hosts: [String]) -> ListFilter {
        var result = self
        result.categories.formIntersection(Set(categories))
        result.tags.formIntersection(Set(tags))
        if case .host(let host) = result.tracker, !hosts.contains(host) {
            result.tracker = nil
        }
        return result
    }
}

/// The transfer list's sort, by the columns the table can sort on.
enum SavedSort {
    private static let defaultsKey = "MainWindow/Sort"
    static let `default` = [TorrentSort(\TorrentItem.addedOn, order: .reverse)]

    private static var columns: [(id: String, keyPath: PartialKeyPath<TorrentItem>, make: (SortOrder) -> TorrentSort)] {
        [
        ("queueOrder", \TorrentItem.queueOrder, { TorrentSort(\TorrentItem.queueOrder, order: $0) }),
        ("name", \TorrentItem.name, { TorrentSort(\TorrentItem.name, order: $0) }),
        ("size", \TorrentItem.size, { TorrentSort(\TorrentItem.size, order: $0) }),
        ("progress", \TorrentItem.progress, { TorrentSort(\TorrentItem.progress, order: $0) }),
        ("statusText", \TorrentItem.statusText, { TorrentSort(\TorrentItem.statusText, order: $0) }),
        ("seeds", \TorrentItem.seeds, { TorrentSort(\TorrentItem.seeds, order: $0) }),
        ("leechers", \TorrentItem.leechers, { TorrentSort(\TorrentItem.leechers, order: $0) }),
        ("speed", \TorrentItem.speed, { TorrentSort(\TorrentItem.speed, order: $0) }),
        ("eta", \TorrentItem.eta, { TorrentSort(\TorrentItem.eta, order: $0) }),
        ("ratio", \TorrentItem.ratio, { TorrentSort(\TorrentItem.ratio, order: $0) }),
        ("category", \TorrentItem.category, { TorrentSort(\TorrentItem.category, order: $0) }),
        ("tagsText", \TorrentItem.tagsText, { TorrentSort(\TorrentItem.tagsText, order: $0) }),
        ("addedOn", \TorrentItem.addedOn, { TorrentSort(\TorrentItem.addedOn, order: $0) }),
        ("trackerHost", \TorrentItem.trackerHost, { TorrentSort(\TorrentItem.trackerHost, order: $0) }),
        ("downloaded", \TorrentItem.downloaded, { TorrentSort(\TorrentItem.downloaded, order: $0) }),
        ("uploaded", \TorrentItem.uploaded, { TorrentSort(\TorrentItem.uploaded, order: $0) }),
        ("savePath", \TorrentItem.savePath, { TorrentSort(\TorrentItem.savePath, order: $0) }),
        ]
    }

    static func restored() -> [TorrentSort] {
        let parts = (UserDefaults.standard.string(forKey: defaultsKey) ?? "").split(separator: ":")
        // The Speed column replaced Down Speed and Up Speed.
        let id = parts.first.map { $0 == "downloadSpeed" || $0 == "uploadSpeed" ? "speed" : String($0) }
        guard parts.count == 2, let column = columns.first(where: { $0.id == id }) else { return Self.default }
        return [column.make(parts[1] == "reverse" ? .reverse : .forward)]
    }

    static func save(_ sortOrder: [TorrentSort]) {
        guard let first = sortOrder.first,
              let column = columns.first(where: { $0.keyPath == first.keyPath }) else { return }
        UserDefaults.standard.set("\(column.id):\(first.order == .reverse ? "reverse" : "forward")", forKey: defaultsKey)
    }
}

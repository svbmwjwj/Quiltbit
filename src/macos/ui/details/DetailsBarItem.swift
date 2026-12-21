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


import SwiftUI

/// An item of the details bar's trailing buttons, which the user arranges
/// with Customize Control Bar, as the toolbar's items with Customize Toolbar. The
/// summary at the leading end is not an item: it is always there.
enum DetailsBarItem: String, CaseIterable, Identifiable {
    case startStop
    case details
    case files
    case connection
    case alternativeSpeed
    case recheck
    case reannounce
    case reveal
    case remove
    case moveToTop
    case moveUp
    case moveDown
    case moveToBottom
    case settings
    case space
    case separator

    var id: Self { self }

    /// Start or Stop, the pages, then the connection and the alternative
    /// speed limits.
    static let defaultSet: [DetailsBarItem] = [.startStop, .space, .details, .files, .separator, .connection, .alternativeSpeed]

    /// A space and a separator can be added more than once, as in the
    /// toolbar; every other item only once.
    var isRepeatable: Bool { self == .space || self == .separator }

    /// Shown only while the torrent queue is on, as in the toolbar.
    var needsQueueing: Bool { [.moveToTop, .moveUp, .moveDown, .moveToBottom].contains(self) }

    var title: String {
        switch self {
        case .startStop: String(localized: "Start or Stop")
        case .details: String(localized: "Details")
        case .files: String(localized: "Files")
        case .connection: String(localized: "Connection")
        case .alternativeSpeed: String(localized: "Alternative Speed Limits")
        case .recheck: String(localized: "Force Recheck")
        case .reannounce: String(localized: "Force Reannounce")
        case .reveal: String(localized: "Show in Finder")
        case .remove: String(localized: "Remove")
        case .moveToTop: String(localized: "Move to Top")
        case .moveUp: String(localized: "Move Up")
        case .moveDown: String(localized: "Move Down")
        case .moveToBottom: String(localized: "Move to Bottom")
        case .settings: String(localized: "Settings")
        case .space: String(localized: "Space")
        case .separator: String(localized: "Separator")
        }
    }

    /// The icon in Customize Control Bar; the bar draws some items by their state.
    /// Show in Finder takes Safari's magnifying glass, since the folder is
    /// the Files page's.
    var systemImage: String? {
        switch self {
        case .startStop: "playpause.fill"
        case .details: "info.circle"
        case .files: TorrentDetails.Tab.files.systemImage
        case .connection: "network"
        case .alternativeSpeed: "tortoise"
        case .recheck: "arrow.triangle.2.circlepath"
        case .reannounce: "megaphone"
        case .reveal: "magnifyingglass"
        case .remove: "trash"
        case .moveToTop: "arrow.up.to.line"
        case .moveUp: "arrow.up"
        case .moveDown: "arrow.down"
        case .moveToBottom: "arrow.down.to.line"
        case .settings: "gearshape"
        case .space, .separator: nil
        }
    }
}

/// The details bar's items in their order, stored in the user defaults as
/// their names separated by commas. An empty string is a bar with no
/// buttons; the default set applies only while nothing is stored.
struct DetailsBarLayout: RawRepresentable, Equatable {
    static let storageKey = "DetailsBar/Items"

    var items: [DetailsBarItem]

    init(items: [DetailsBarItem] = DetailsBarItem.defaultSet) {
        self.items = items
    }

    init?(rawValue: String) {
        items = rawValue.split(separator: ",").compactMap { DetailsBarItem(rawValue: String($0)) }
    }

    var rawValue: String {
        items.map(\.rawValue).joined(separator: ",")
    }

    /// Puts `item` at `index`, moving it there if it is already in the bar
    /// and may be there only once.
    mutating func insert(_ item: DetailsBarItem, at index: Int) {
        var index = index
        if !item.isRepeatable, let old = items.firstIndex(of: item) {
            items.remove(at: old)
            if old < index { index -= 1 }
        }
        items.insert(item, at: min(max(index, 0), items.count))
    }

    /// Moves the item at `source` so that it lands before the item now at
    /// `destination`, or at the end.
    mutating func move(from source: Int, to destination: Int) {
        guard items.indices.contains(source) else { return }
        let item = items.remove(at: source)
        let index = destination > source ? destination - 1 : destination
        items.insert(item, at: min(max(index, 0), items.count))
    }
}

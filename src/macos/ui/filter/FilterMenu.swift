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
import SwiftUI

/// The toolbar's filter menu, as Music's: the status filters in a checked
/// list, then the categories, tags and trackers in submenus, and the sort.
/// All four filter dimensions compose with AND; categories and tags support
/// multi-select with OR semantics inside each group. Each item counts the
/// torrents matching it.
///
/// Built as an AppKit `NSMenu` popped up on demand rather than a SwiftUI
/// `Menu`: observing `model.torrents` directly in `body` would cause
/// SwiftUI to rebuild the menu on every periodic refresh and dismiss it
/// while open.
struct FilterMenu: View {
    @Environment(SessionModel.self) private var model

    var body: some View {
        Button {
            showMenu()
        } label: {
            Label {
                Text("Filter")
            } icon: {
                FilterMenuIcon(isFiltering: model.listFilter.isFiltering, hasTrackerErrors: model.hasTrackerErrors)
            }
        }
        .help(model.hasTrackerErrors
              ? "Filter and sort the torrents. A tracker answered some of them with an error: see Trackers > Tracker Error."
              : "Filter and sort the torrents")
    }

    private func showMenu() {
        guard let window = NSApp.currentEvent?.window ?? NSApp.keyWindow ?? NSApp.mainWindow,
              let (view, point) = menuAnchor(in: window) else { return }
        let model = self.model
        let menu = FilterMenuBuilder.makeMenu(model: model)
        menu.popUp(positioning: nil, at: point, in: view)
    }

    private func menuAnchor(in window: NSWindow) -> (NSView, NSPoint)? {
        if let event = NSApp.currentEvent,
           event.window === window,
           event.type == .leftMouseUp || event.type == .leftMouseDown,
           let contentView = window.contentView {
            if let frameView = contentView.superview,
               let hit = frameView.hitTest(event.locationInWindow),
               let control = sequence(first: hit, next: \.superview)
                .prefix(while: { $0 !== frameView })
                .first(where: { $0 is NSControl }) {
                return (control, menuOrigin(below: control))
            }
            return (contentView, contentView.convert(event.locationInWindow, from: nil))
        }
        if let toolbarItem = window.toolbar?.visibleItems?.first(where: {
            $0.itemIdentifier.rawValue == "statusFilter" || $0.itemIdentifier.rawValue.hasSuffix(".statusFilter")
        }),
           let view = toolbarItem.view,
           view.window === window {
            return (view, menuOrigin(below: view))
        }
        guard let contentView = window.contentView else { return nil }
        let origin = NSPoint(
            x: max(0, contentView.bounds.maxX - 220),
            y: contentView.isFlipped ? 4 : contentView.bounds.maxY - 4
        )
        return (contentView, origin)
    }

    private func menuOrigin(below view: NSView) -> NSPoint {
        NSPoint(x: view.bounds.minX, y: view.isFlipped ? view.bounds.maxY + 4 : view.bounds.minY - 4)
    }
}

@MainActor
private enum FilterMenuBuilder {
    static func makeMenu(model: SessionModel) -> NSMenu {
        let menu = NSMenu()
        for filter in StatusFilter.allCases {
            menu.addItem(filterItem(
                filter.title,
                count: model.count(.status(filter)),
                isSelected: model.listFilter.status == filter
            ) {
                if model.listFilter.status != filter {
                    model.listFilter.status = filter
                }
            })
        }
        menu.addItem(.separator())
        menu.addItem(submenuItem(
            String(localized: "Categories"),
            menu: makeCategoriesMenu(model: model),
            isActive: !model.listFilter.isAllCategories
        ))
        menu.addItem(submenuItem(
            String(localized: "Tags"),
            menu: makeTagsMenu(model: model),
            isActive: !model.listFilter.isAllTags
        ))
        menu.addItem(submenuItem(
            String(localized: "Trackers"),
            menu: makeTrackersMenu(model: model),
            isActive: model.listFilter.tracker != nil
        ))
        if model.listFilter.isFiltering {
            menu.addItem(.separator())
            menu.addItem(MenuAction(String(localized: "Clear Filters")) {
                model.listFilter.reset()
            })
        }
        menu.addItem(.separator())
        menu.addItem(submenuItem(String(localized: "Sort By"), menu: makeSortMenu(model: model)))
        return menu
    }

    private static func makeCategoriesMenu(model: SessionModel) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(filterItem(
            String(localized: "All"),
            count: model.torrents.count,
            isSelected: model.listFilter.isAllCategories
        ) {
            if !model.listFilter.isAllCategories {
                model.listFilter.clearCategories()
            }
        })
        menu.addItem(filterItem(
            String(localized: "Uncategorized"),
            count: model.count(.uncategorized),
            isSelected: model.listFilter.includeUncategorized
        ) {
            model.listFilter.toggleUncategorized()
        })
        if !model.categories.isEmpty {
            menu.addItem(.separator())
        }
        for category in model.categories {
            let name = category.name
            menu.addItem(filterItem(
                name,
                count: model.count(.category(name)),
                isSelected: model.listFilter.categories.contains(name)
            ) {
                model.listFilter.toggleCategory(name)
            })
        }
        menu.addItem(.separator())
        menu.addItem(MenuAction(String(localized: "Manage Categories…")) {
            model.isManagingCategories = true
        })
        return menu
    }

    private static func makeTagsMenu(model: SessionModel) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(filterItem(
            String(localized: "All"),
            count: model.torrents.count,
            isSelected: model.listFilter.isAllTags
        ) {
            if !model.listFilter.isAllTags {
                model.listFilter.clearTags()
            }
        })
        menu.addItem(filterItem(
            String(localized: "Untagged"),
            count: model.count(.untagged),
            isSelected: model.listFilter.includeUntagged
        ) {
            model.listFilter.toggleUntagged()
        })
        if !model.tags.isEmpty {
            menu.addItem(.separator())
        }
        for tag in model.tags {
            menu.addItem(filterItem(
                tag,
                count: model.count(.tag(tag)),
                isSelected: model.listFilter.tags.contains(tag)
            ) {
                model.listFilter.toggleTag(tag)
            })
        }
        menu.addItem(.separator())
        menu.addItem(MenuAction(String(localized: "Manage Tags…")) {
            model.isManagingTags = true
        })
        return menu
    }

    private static func makeTrackersMenu(model: SessionModel) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(filterItem(
            String(localized: "All"),
            count: model.torrents.count,
            isSelected: model.listFilter.tracker == nil
        ) {
            if model.listFilter.tracker != nil {
                model.listFilter.tracker = nil
            }
        })
        let presets: [(String, TrackerFilter)] = [
            (String(localized: "Tracker Error"), .trackerError),
            (String(localized: "Unreachable"), .unreachable),
            (String(localized: "Trackerless"), .trackerless)
        ]
        for (title, target) in presets {
            menu.addItem(filterItem(
                title,
                count: model.count(.tracker(target)),
                isSelected: model.listFilter.tracker == target
            ) {
                if model.listFilter.tracker != target {
                    model.listFilter.tracker = target
                }
            })
        }
        let hosts = model.trackerHosts
        if !hosts.isEmpty {
            menu.addItem(.separator())
        }
        for entry in hosts {
            let target = TrackerFilter.host(entry.host)
            menu.addItem(filterItem(
                entry.host,
                count: entry.count,
                isSelected: model.listFilter.tracker == target
            ) {
                if model.listFilter.tracker != target {
                    model.listFilter.tracker = target
                }
            })
        }
        return menu
    }

    private static func makeSortMenu(model: SessionModel) -> NSMenu {
        let menu = NSMenu()
        let order = model.sortOrder.first?.order ?? .forward
        menu.addItem(sortItem(String(localized: "Name"), \TorrentItem.name, order: order, model: model))
        menu.addItem(sortItem(String(localized: "Size"), \TorrentItem.size, order: order, model: model))
        menu.addItem(sortItem(String(localized: "Progress"), \TorrentItem.progress, order: order, model: model))
        menu.addItem(sortItem(String(localized: "Status"), \TorrentItem.statusText, order: order, model: model))
        menu.addItem(sortItem(String(localized: "Ratio"), \TorrentItem.ratio, order: order, model: model))
        menu.addItem(sortItem(String(localized: "Added On"), \TorrentItem.addedOn, order: order, model: model))
        menu.addItem(sortItem(String(localized: "Category"), \TorrentItem.category, order: order, model: model))
        menu.addItem(sortItem(String(localized: "Tracker"), \TorrentItem.trackerHost, order: order, model: model))
        menu.addItem(.separator())
        menu.addItem(orderItem(String(localized: "Ascending"), .forward, currentOrder: order, model: model))
        menu.addItem(orderItem(String(localized: "Descending"), .reverse, currentOrder: order, model: model))
        return menu
    }

    /// A filter, checked while chosen, with its count of torrents.
    private static func filterItem(
        _ title: String,
        count: Int,
        isSelected: Bool,
        action: @escaping @MainActor () -> Void
    ) -> NSMenuItem {
        let item = MenuAction("\(title) (\(count))", handler: action)
        item.state = isSelected ? .on : .off
        return item
    }

    private static func sortItem<Value: Comparable>(
        _ title: String,
        _ keyPath: KeyPath<TorrentItem, Value> & Sendable,
        order: SortOrder,
        model: SessionModel
    ) -> NSMenuItem {
        sortItem(title, TorrentSort(keyPath, order: order), model: model)
    }

    /// Text as the table sorts it, in Finder's order of numbers in names.
    private static func sortItem(
        _ title: String,
        _ keyPath: KeyPath<TorrentItem, String> & Sendable,
        order: SortOrder,
        model: SessionModel
    ) -> NSMenuItem {
        sortItem(title, TorrentSort(keyPath, order: order), model: model)
    }

    private static func sortItem(_ title: String, _ sort: TorrentSort, model: SessionModel) -> NSMenuItem {
        let item = MenuAction(title) {
            model.sortOrder = [sort]
        }
        item.state = model.sortOrder.first?.keyPath == sort.keyPath ? .on : .off
        return item
    }

    private static func orderItem(
        _ title: String,
        _ targetOrder: SortOrder,
        currentOrder: SortOrder,
        model: SessionModel
    ) -> NSMenuItem {
        let item = MenuAction(title) {
            guard !model.sortOrder.isEmpty else { return }
            model.sortOrder[0].order = targetOrder
        }
        item.state = currentOrder == targetOrder ? .on : .off
        return item
    }

    private static func submenuItem(_ title: String, menu: NSMenu, isActive: Bool = false) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        item.state = isActive ? .on : .off
        return item
    }
}

@MainActor
private final class MenuAction: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(_ title: String, handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func run() {
        handler()
    }
}

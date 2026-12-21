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
import QuiltbitServices

/// The front-end's view of the session. Copies the core's state when it
/// changes, at most a few times a second, and forwards actions to it.
@MainActor
@Observable
final class SessionModel {
    private(set) var torrents: [TorrentItem] = []
    private(set) var categories: [CategoryItem] = []
    private(set) var tags: [String] = []
    private(set) var downloadSpeed: Int64 = 0
    private(set) var uploadSpeed: Int64 = 0
    private(set) var hasIncomingConnections = false
    /// The session's totals, for the statistics page.
    private(set) var transferStatus: QBTTransferStatus?
    private(set) var isRestored = false
    private(set) var isAlternativeSpeedEnabled = false
    private(set) var isQueueingEnabled = QBTTorrentOptions.isQueueingEnabled
    private(set) var torrentMode: QBTTorrentMode = QBTSettings.torrentMode
    var isBTMode: Bool { torrentMode == .bt }
    private(set) var publicTorrentCount = 0
    /// Whether a tracker answered any torrent with an error, for the filter
    /// menu's badge and tooltip.
    private(set) var hasTrackerErrors = false
    /// Goes up with every refresh, so that views showing more than the
    /// table (the details panel) know when to look again.
    private(set) var refreshCount = 0
    /// The details card over the table: hidden at first, so that selecting
    /// a torrent does not open it; the control bar's Details and Files,
    /// Show Details in the context menu and View > Show Details (⌥⌘I) open
    /// it, and it stays as the user leaves it.
    var isDetailsShown = SessionModel.storedDetailsShown() {
        didSet { UserDefaults.standard.set(isDetailsShown, forKey: "Details/Shown") }
    }
    /// Goes up each time the transfer list's columns should be sized to fit.
    var columnFitRequest = 0

    /// Early test versions showed the details at first and stored that;
    /// the stored value is dropped once, so that they start hidden.
    private static func storedDetailsShown() -> Bool {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "Details/ShownReset") {
            defaults.removeObject(forKey: "Details/Shown")
            defaults.set(true, forKey: "Details/ShownReset")
        }
        return defaults.bool(forKey: "Details/Shown")
    }

    /// The page the main window shows, remembered across launches.
    var page = MainPage(rawValue: UserDefaults.standard.string(forKey: "MainWindow/Page") ?? "") ?? .transfers {
        didSet {
            UserDefaults.standard.set(page.rawValue, forKey: "MainWindow/Page")
            HangLog.note("page: \(page.rawValue)")
        }
    }
    /// The composite filter the toolbar's filter menu chose.
    var listFilter = ListFilter.restored() {
        didSet { listFilter.save() }
    }
    /// The transfer list's sort, which the table's headers and the filter
    /// menu's "Sort By" both change.
    var sortOrder = SavedSort.restored() {
        didSet { SavedSort.save(sortOrder) }
    }
    var searchText = ""
    var selection = Set<TorrentItem.ID>() {
        didSet {
            if selection != oldValue {
                HangLog.noteSelection(torrents(selection))
            }
        }
    }

    // Sheets the menus can open.
    var isAddingLinks = false
    var editedCategory: CategoryEditor.Mode?
    var isManagingCategories = false
    var isManagingTags = false
    var torrentsToRemove: [TorrentItem] = []
    var torrentSheet: TorrentSheet?

    private let session = QBTSession.shared
    private let core = CoreTorrents.shared
    private var isFilterValidated = false
    private var pendingAdds: [() -> Void] = []

    init() {
        // The core's list comes through CoreTorrents, after the background
        // services have seen it.
        core.addListener { [weak self] in
            self?.update()
        }
        refresh()
    }

    /// Reads the core's state now.
    func refresh() {
        core.refresh()
    }

    func setTorrentMode(_ mode: QBTTorrentMode) {
        guard mode != torrentMode else { return }
        QBTSettings.torrentMode = mode
        torrentMode = mode
        update()
        refresh()
    }

    private func update() {
        isRestored = core.isRestored
        let mode = QBTSettings.torrentMode
        if torrentMode != mode {
            torrentMode = mode
        }
        publicTorrentCount = core.torrents.count { !($0.hasMetadata && $0.isPrivate) }
        let visibleCoreTorrents = mode == .bt
            ? core.torrents
            : core.torrents.filter { $0.hasMetadata && $0.isPrivate }
        torrents = visibleCoreTorrents.map { torrent in
            var item = TorrentItem(torrent)
            item.isWaitingForDrive = DriveMonitor.shared.isWaiting(torrent.torrentID)
            item.isWaitingForSpace = SpaceGuard.shared.isWaiting(torrent)
            item.move = MoveMonitor.shared.statuses[torrent.torrentID]
            return item
        }
        categories = session.categories
            .map(CategoryItem.init)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        tags = QBTTorrentOptions.allTags.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let status = session.transferStatus
        if mode == .bt {
            downloadSpeed = status.downloadSpeed
            uploadSpeed = status.uploadSpeed
        } else {
            downloadSpeed = torrents.reduce(0) { $0 + $1.downloadSpeed }
            uploadSpeed = torrents.reduce(0) { $0 + $1.uploadSpeed }
        }
        hasIncomingConnections = status.hasIncomingConnections
        transferStatus = status
        let alternativeSpeed = QBTSpeedLimits.isAlternativeEnabled
        if isAlternativeSpeedEnabled != alternativeSpeed {
            isAlternativeSpeedEnabled = alternativeSpeed
        }
        let queueing = QBTTorrentOptions.isQueueingEnabled
        if isQueueingEnabled != queueing {
            isQueueingEnabled = queueing
        }
        let trackerErrors = torrents.contains(where: TrackerFilter.trackerError.matches)
        if hasTrackerErrors != trackerErrors {
            hasTrackerErrors = trackerErrors
        }
        if !selection.isEmpty {
            let remaining = selection.intersection(torrents.map(\.id))
            if remaining != selection {
                selection = remaining
            }
        }
        if isRestored, !isFilterValidated {
            // The saved category, tag or tracker may be gone by now.
            isFilterValidated = true
            let validated = listFilter.validated(categories: categories.map(\.name), tags: tags,
                                                 hosts: trackerHosts.map(\.host))
            if listFilter != validated {
                listFilter = validated
            }
        }
        refreshCount += 1
        if isRestored, !pendingAdds.isEmpty {
            let adds = pendingAdds
            pendingAdds = []
            adds.forEach { $0() }
        }
    }

    // MARK: Filtering

    var visibleTorrents: [TorrentItem] {
        torrents.filter { torrent in
            listFilter.matches(torrent)
                && (searchText.isEmpty || torrent.name.localizedCaseInsensitiveContains(searchText))
        }
    }

    /// How many torrents the filter shows, before the name filter.
    func count(_ filter: ListFilter) -> Int {
        torrents.count(where: filter.matches)
    }

    /// Tracker hosts, by how many torrents use them.
    var trackerHosts: [(host: String, count: Int)] {
        Dictionary(grouping: torrents.filter { !$0.tracker.isEmpty }, by: \.trackerHost)
            .map { (host: $0.key, count: $0.value.count) }
            .sorted { $0.host.localizedStandardCompare($1.host) == .orderedAscending }
    }

    /// The one torrent the details panel shows.
    var inspectedTorrent: TorrentItem? {
        guard selection.count == 1, let id = selection.first else { return nil }
        return torrents.first { $0.id == id }
    }

    func torrents(_ ids: Set<TorrentItem.ID>) -> [TorrentItem] {
        torrents.filter { ids.contains($0.id) }
    }

    // MARK: Torrent actions

    func start(_ ids: Set<TorrentItem.ID>) {
        session.startTorrents(Array(ids))
    }

    func stop(_ ids: Set<TorrentItem.ID>) {
        session.stopTorrents(Array(ids))
    }

    func recheck(_ ids: Set<TorrentItem.ID>) {
        guard confirmRecheck() else { return }
        session.recheckTorrents(Array(ids))
    }

    func reannounce(_ ids: Set<TorrentItem.ID>) {
        session.reannounceTorrents(Array(ids))
    }

    /// Asks how to remove the torrents, or, when the user turned that off,
    /// removes them and keeps their files, as the Qt UI does.
    func requestRemoval(_ torrents: [TorrentItem]) {
        if QBTBehaviorSettings.confirmTorrentDeletion {
            torrentsToRemove = torrents
        } else {
            remove(torrents, deleteFiles: false)
        }
    }

    func remove(_ torrents: [TorrentItem], deleteFiles: Bool) {
        session.removeTorrents(torrents.map(\.id), deleteFiles: deleteFiles)
    }

    func setCategory(_ category: String, for ids: Set<TorrentItem.ID>) {
        session.setCategory(category, forTorrents: Array(ids))
    }

    func copyMagnetLinks(_ ids: Set<TorrentItem.ID>) {
        let publicIDs = torrents(ids).filter { !$0.isPrivateTorrent }.map(\.id)
        let links = publicIDs.compactMap { session.magnetURI(forTorrent: $0) }
        guard !links.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(links.joined(separator: "\n"), forType: .string)
    }

    func revealInFinder(_ ids: Set<TorrentItem.ID>) {
        let urls = torrents(ids).map { URL(fileURLWithPath: $0.contentPath) }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    /// Adds `.torrent` files, magnet links (in BT mode) or URLs, through the
    /// "Add Torrent" dialog unless the user turned it off.
    func add(_ sources: [String], category: String = "", stopped: Bool = false) {
        guard !sources.isEmpty else { return }
        // Files opened from Finder can arrive at launch, before the core can
        // add torrents. They wait for the session to be restored.
        guard session.isRestored else {
            pendingAdds.append({ [weak self] in self?.add(sources, category: category, stopped: stopped) })
            return
        }
        if QBTAddTorrentDefaults.dialogEnabled {
            AddTorrentWindows.shared.present(sources, category: category, stopped: stopped, model: self)
            return
        }
        session.addSources(sources, category: category, stopped: stopped)
    }

    func toggleAlternativeSpeedLimits() {
        QBTSpeedLimits.isAlternativeEnabled.toggle()
        isAlternativeSpeedEnabled = QBTSpeedLimits.isAlternativeEnabled
    }

    // MARK: Categories

    /// The category the filter menu chose, offered as the default for new torrents.
    var selectedCategory: String {
        guard listFilter.categories.count == 1, !listFilter.includeUncategorized else { return "" }
        return listFilter.categories.first ?? ""
    }

    func addCategory(_ name: String, savePath: String) -> Bool {
        session.addCategory(name, savePath: savePath)
    }

    func setSavePath(_ savePath: String, forCategory name: String) -> Bool {
        session.setSavePath(savePath, forCategory: name)
    }

    func removeCategory(_ name: String) {
        if listFilter.categories.contains(name) {
            listFilter.categories.remove(name)
        }
        session.removeCategory(name)
    }

    func isValidCategoryName(_ name: String) -> Bool {
        session.isValidCategoryName(name)
    }
}

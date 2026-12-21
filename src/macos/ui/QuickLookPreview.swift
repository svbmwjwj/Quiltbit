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
import QBTBridge
import Quartz
import UniformTypeIdentifiers

/// Previews files with Quick Look, as Space does in Finder. The torrent list
/// and the Files tab each hand it the files of their selection; the app
/// delegate gives it control of the shared preview panel.
@MainActor
final class QuickLookPreview: NSObject {
    static let shared = QuickLookPreview()

    /// The list whose selection the panel shows.
    enum Source: Equatable {
        case torrents
        case files(torrentID: String)
    }

    private var source: Source?
    private var items: [URL] = []
    /// The table that the panel's arrow keys move through.
    private weak var table: NSResponder?
    /// The folders that hold the links to unfinished files.
    private var linkFolders: [URL] = []

    /// Whether the panel is open on the source's files.
    func isShown(for source: Source) -> Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible && self.source == source
    }

    /// Opens the panel on the files, or closes it if it shows the source's.
    func toggle(_ source: Source, urls: [URL]) {
        if isShown(for: source) {
            QLPreviewPanel.shared().orderOut(nil)
            return
        }
        let previewed = previewable(urls)
        guard !previewed.isEmpty, let panel = QLPreviewPanel.shared() else { return }
        HangLog.logQuickLook(previewed, following: false)
        self.source = source
        items = previewed
        table = NSApp.keyWindow?.firstResponder
        panel.updateController()
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
        panel.makeKeyAndOrderFront(nil)
    }

    /// Follows the source's selection while the panel shows its files.
    func selectionChanged(_ source: Source, urls: [URL]) {
        guard isShown(for: source) else { return }
        items = previewable(urls)
        HangLog.logQuickLook(items, following: true)
        QLPreviewPanel.shared().reloadData()
    }

    // MARK: Panel control, through the app delegate

    fileprivate var hasItems: Bool { !items.isEmpty }

    fileprivate func begin(_ panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
    }

    fileprivate func end(_ panel: QLPreviewPanel) {
        panel.dataSource = nil
        panel.delegate = nil
        source = nil
        items = []
        for folder in linkFolders {
            try? FileManager.default.removeItem(at: folder)
        }
        linkFolders = []
    }

    // MARK: Files

    /// The files that are on disk. Unfinished files that end in ".!qB" are
    /// shown through a link with their real name, so that Quick Look knows
    /// their type; the ones of a type it doesn't know are left out.
    private func previewable(_ urls: [URL]) -> [URL] {
        urls.compactMap { url in
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            guard url.pathExtension == "!qB" else { return url }
            return link(toUnfinished: url)
        }
    }

    /// A hard link, since Quick Look follows a symbolic one to the ".!qB"
    /// name. It goes in a temporary folder on the file's own volume, which
    /// must support hard links.
    private func link(toUnfinished url: URL) -> URL? {
        let realName = url.deletingPathExtension().lastPathComponent
        guard let type = UTType(filenameExtension: (realName as NSString).pathExtension), !type.isDynamic,
              let folder = try? FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                        appropriateFor: url, create: true) else { return nil }
        linkFolders.append(folder)
        let link = folder.appending(path: realName)
        do {
            try FileManager.default.linkItem(at: url, to: link)
        } catch {
            return nil
        }
        return link
    }
}

extension QuickLookPreview: @preconcurrency QLPreviewPanelDataSource, @preconcurrency QLPreviewPanelDelegate {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        items.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        items[index] as NSURL
    }

    /// Up and down arrows move the table's selection, as in Finder.
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown, let table,
              let key = event.charactersIgnoringModifiers?.unicodeScalars.first,
              [NSUpArrowFunctionKey, NSDownArrowFunctionKey].contains(Int(key.value)) else { return false }
        table.keyDown(with: event)
        return true
    }
}

/// The panel asks along the responder chain, on the main thread.
extension AppDelegate {
    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        MainActor.assumeIsolated { QuickLookPreview.shared.hasItems }
    }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated { QuickLookPreview.shared.begin(panel) }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated { QuickLookPreview.shared.end(panel) }
    }
}

extension SessionModel {
    /// What Quick Look shows for the torrents: the same as opening them
    /// opens. Torrents whose files can't be reached now are left out.
    func quickLookURLs(_ torrents: [TorrentItem]) -> [URL] {
        torrents.compactMap { torrent in
            guard !torrent.isWaitingForDrive, torrent.state != .moving, torrent.move == nil,
                  let path = QBTTorrentOptions.pathToOpen(forTorrent: torrent.id) else { return nil }
            return URL(fileURLWithPath: path)
        }
    }

    func toggleQuickLook(_ torrents: [TorrentItem]) {
        QuickLookPreview.shared.toggle(.torrents, urls: quickLookURLs(torrents))
    }
}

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
import UniformTypeIdentifiers

/// The sheets that per-torrent actions open over the main window.
enum TorrentSheet: Identifiable, Hashable {
    case rename(TorrentItem)
    /// Speed and share limits.
    case options(Set<TorrentItem.ID>)
    case addTags(Set<TorrentItem.ID>)
    case newTag

    var id: Self { self }
}

/// Per-torrent actions, as the Qt UI's transfer list context menu offers.
extension SessionModel {
    func options(_ ids: Set<TorrentItem.ID>) -> [QBTTorrentOptionsState] {
        ids.compactMap { QBTTorrentOptions.options(forTorrent: $0) }
    }

    /// Asks before a recheck, unless the user turned that off.
    func confirmRecheck() -> Bool {
        guard QBTAdvancedSettings.confirmTorrentRecheck else { return true }
        let alert = NSAlert()
        alert.messageText = String(localized: "Recheck the selected torrents?")
        alert.addButton(withTitle: String(localized: "Recheck"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: Opening

    /// Opens the torrents' content, finished or not: a torrent's only file
    /// with its default app, or else its folder. Says why for the ones whose
    /// files are not there.
    func open(_ ids: Set<TorrentItem.ID>) {
        let items = torrents(ids).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        guard !items.isEmpty else { return }
        HangLog.note("open: \(items.count) torrent(s)")
        if items.count > 5 {
            let alert = NSAlert()
            alert.messageText = String(localized: "Open \(items.count) torrents?")
            alert.informativeText = String(localized: "Each one opens in its app or in a Finder window.")
            alert.addButton(withTitle: String(localized: "Open"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        let problems = items.compactMap { torrent in
            openContent(of: torrent).map { (torrent.name, $0) }
        }
        guard !problems.isEmpty else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        if items.count == 1, let (name, reason) = problems.first {
            alert.messageText = String(localized: "“\(name)” can’t be opened.")
            alert.informativeText = reason
        } else {
            alert.messageText = String(localized: "Some torrents can’t be opened.")
            alert.informativeText = problems.map { "\($0.0): \($0.1)" }.joined(separator: "\n\n")
        }
        alert.runModal()
    }

    /// Opens one torrent's content; nil when it did, else why it can't.
    private func openContent(of torrent: TorrentItem) -> String? {
        if torrent.isWaitingForDrive {
            return String(localized: "Its drive is not connected.")
        }
        if torrent.state == .moving || torrent.move != nil {
            return String(localized: "Its files are being moved. Try again when the move is done.")
        }
        guard let path = QBTTorrentOptions.pathToOpen(forTorrent: torrent.id) else {
            return String(localized: "It has no metadata yet, so its files are not known.")
        }
        let url = URL(fileURLWithPath: path)
        let parts = url.pathComponents
        if parts.count > 2, parts[1] == "Volumes", !FileManager.default.fileExists(atPath: "/Volumes/\(parts[2])") {
            return String(localized: "The drive “\(parts[2])” is not connected.")
        }
        if torrent.progress == 0 {
            return String(localized: "Nothing has been downloaded yet.")
        }
        if torrent.state == .missingFiles || !FileManager.default.fileExists(atPath: path) {
            return String(localized: "Its files are not in “\(url.deletingLastPathComponent().path)”. They may have been moved or deleted.")
        }
        // Unfinished files can end in ".!qB", which this app would open:
        // open them with the app for the real name instead.
        if url.pathExtension == "!qB" {
            let name = url.deletingPathExtension()
            guard let type = UTType(filenameExtension: name.pathExtension),
                  let app = NSWorkspace.shared.urlForApplication(toOpen: type) else {
                return String(localized: "No app is set to open “\(name.lastPathComponent)”.")
            }
            HangLog.logOpen(url, of: torrent, with: app)
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            return nil
        }
        HangLog.logOpen(url, of: torrent)
        return NSWorkspace.shared.open(url) ? nil : String(localized: "No app is set to open “\(url.lastPathComponent)”.")
    }

    // MARK: Moving and naming

    /// Asks for a folder and moves the torrents' files there.
    func chooseLocation(for ids: Set<TorrentItem.ID>) {
        let panel = NSOpenPanel()
        panel.message = String(localized: "Choose the folder to move the files to")
        panel.prompt = String(localized: "Move")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        if let first = torrents(ids).first {
            panel.directoryURL = URL(fileURLWithPath: first.savePath)
        }
        if panel.runModal() == .OK, let url = panel.url {
            QBTTorrentOptions.moveTorrents(Array(ids), toFolder: url.path)
        }
    }

    func rename(_ id: TorrentItem.ID, to name: String) {
        QBTTorrentOptions.renameTorrent(id, to: name)
        refresh()
    }

    // MARK: Tags

    func addTag(_ tag: String, to ids: Set<TorrentItem.ID>) {
        QBTTorrentOptions.addTag(tag, toTorrents: Array(ids))
        refresh()
    }

    func removeTag(_ tag: String, from ids: Set<TorrentItem.ID>) {
        QBTTorrentOptions.removeTag(tag, fromTorrents: Array(ids))
        refresh()
    }

    func removeAllTags(from ids: Set<TorrentItem.ID>) {
        if QBTAdvancedSettings.confirmRemoveAllTags {
            let alert = NSAlert()
            alert.messageText = String(localized: "Remove all tags from the selected torrents?")
            alert.addButton(withTitle: String(localized: "Remove"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        QBTTorrentOptions.removeAllTags(fromTorrents: Array(ids))
        refresh()
    }

    func deleteTag(_ tag: String) {
        if listFilter.tags.contains(tag) {
            listFilter.tags.remove(tag)
        }
        QBTTorrentOptions.deleteTag(tag)
        refresh()
    }

    // MARK: Queue

    enum QueueMove {
        case up, down, top, bottom
    }

    func moveInQueue(_ ids: Set<TorrentItem.ID>, _ move: QueueMove) {
        let list = Array(ids)
        switch move {
        case .up: QBTTorrentOptions.increaseQueuePosition(ofTorrents: list)
        case .down: QBTTorrentOptions.decreaseQueuePosition(ofTorrents: list)
        case .top: QBTTorrentOptions.moveTorrents(toQueueTop: list)
        case .bottom: QBTTorrentOptions.moveTorrents(toQueueBottom: list)
        }
        refresh()
    }

    // MARK: Copy and export

    func copy(_ lines: [String]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }

    /// Asks for a folder and saves the torrents' .torrent files there.
    func exportTorrents(_ ids: Set<TorrentItem.ID>) {
        let panel = NSOpenPanel()
        panel.message = String(localized: "Choose the folder to save the .torrent files to")
        panel.prompt = String(localized: "Export")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let errors = QBTTorrentOptions.exportTorrents(Array(ids), toFolder: url.path)
        guard !errors.isEmpty else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Some .torrent files could not be exported.")
        alert.informativeText = errors.joined(separator: "\n")
        alert.runModal()
    }
}

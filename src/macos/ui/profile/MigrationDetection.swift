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

/// Another client found on this Mac, in its standard folder.
struct MigrationDetection: Identifiable, Sendable {
    var source: MigrationSource
    /// nil when the client keeps its torrents in a database.
    var torrentCount: Int?

    var id: MigrationSource { source }

    var title: String {
        if let torrentCount {
            String(localized: "Found \(source.name), \(torrentCount) torrents")
        } else {
            String(localized: "Found \(source.name)")
        }
    }

    /// The clients with torrents in their standard folders.
    static func detect() -> [MigrationDetection] {
        let fileManager = FileManager.default
        func count(_ folder: URL, suffix: String) -> Int {
            ((try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(suffix) }.count
        }
        var found: [MigrationDetection] = []
        let qBittorrent = MigrationSource.qBittorrent.defaultFolder
        let resumeCount = count(qBittorrent.appending(path: "BT_backup"), suffix: ".fastresume")
        if resumeCount > 0 {
            found.append(MigrationDetection(source: .qBittorrent, torrentCount: resumeCount))
        } else if fileManager.fileExists(atPath: qBittorrent.appending(path: "torrents.db").path) {
            found.append(MigrationDetection(source: .qBittorrent, torrentCount: nil))
        }
        let transmission = MigrationSource.transmission.defaultFolder
        let torrentCount = max(count(transmission.appending(path: "Torrents"), suffix: ".torrent"),
                               count(transmission.appending(path: "torrents"), suffix: ".torrent"))
        if torrentCount > 0 {
            found.append(MigrationDetection(source: .transmission, torrentCount: torrentCount))
        }
        return found
    }
}

/// Once, on a launch with no torrents: offers to import those of the other
/// clients found on this Mac.
@MainActor
enum MigrationOffer {
    private static let shownKey = "Migration/OfferShown"

    static func showIfNeeded(in window: NSWindow) {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: shownKey), MigrationCommands.launchOutcome == nil,
              ConfigurationCommands.launchOutcome == nil, isLibraryEmpty
        else { return }
        let found = MigrationDetection.detect()
        guard !found.isEmpty else { return }
        defaults.set(true, forKey: shownKey)

        let alert = NSAlert()
        alert.messageText = String(localized: "Move your torrents to Quiltbit?")
        alert.informativeText = found.map(\.title).joined(separator: "\n") + "\n\n"
            + String(localized: "Quiltbit can add them with their save paths, categories, tags and upload totals, so that they keep seeding without downloading again. Quit the other client first. You can also do this later in Settings > Migration.")
        for detection in found {
            alert.addButton(withTitle: String(localized: "Import from \(detection.source.name)…"))
        }
        alert.addButton(withTitle: String(localized: "Not Now"))
        alert.beginSheetModal(for: window) { response in
            let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            guard found.indices.contains(index) else { return }
            // After the sheet has gone.
            DispatchQueue.main.async {
                MigrationCommands.importTorrents(from: found[index].source, folder: found[index].source.defaultFolder)
            }
        }
    }

    /// No torrent in the profile's BT_backup, which the core fills as soon
    /// as a torrent is added.
    private static var isLibraryEmpty: Bool {
        let backup = ProfileFolders.current.data + "/BT_backup"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: backup)) ?? []
        return !names.contains { $0.hasSuffix(".fastresume") }
    }
}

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

/// Import from qBittorrent… and Import from Transmission…: adds the other
/// client's torrents to this profile, with their state, so that they keep
/// seeding without downloading again.
@MainActor
enum MigrationCommands {
    /// What the import done as this instance started came to, shown once
    /// its window is up.
    static var launchOutcome: MigrationFiles.Outcome?

    /// Imports from `folder`, or from a folder the user chooses when nil.
    static func importTorrents(from source: MigrationSource, folder chosen: URL? = nil) {
        guard confirmSourceQuit(source) else { return }
        guard let folder = chosen ?? chooseFolder(for: source) else { return }

        let targets = ProfileFolders.current
        let allowPublic = QBTSettings.torrentMode == .bt
        Task {
            let result = await Task.detached {
                try MigrationSources.scan(source, folder: folder, targets: targets, allowPublic: allowPublic)
            }.result
            switch result {
            case let .failure(error):
                showMessage(String(localized: "The torrents could not be imported. Nothing was changed."), error.localizedDescription)
            case let .success(scan):
                await stageAndConfirm(scan, from: source, targets: targets)
            }
        }
    }

    /// Writes the torrents to import next to the profile's data, asks, and
    /// restarts to add them. `remote` names the other computer's client,
    /// which must stop seeding them.
    static func stageAndConfirm(_ scan: MigrationSources.Scan, from source: MigrationSource, targets: ProfileFolders, remote: String? = nil) async {
        let dataFolder = URL(fileURLWithPath: targets.data)
        // Next to the data, so that its files can be moved in place.
        let staging = dataFolder.deletingLastPathComponent().appending(path: dataFolder.lastPathComponent + "_migration")
        let result = await Task.detached { try MigrationFiles.stage(scan, in: staging) }.result
        switch result {
        case let .failure(error):
            try? FileManager.default.removeItem(at: staging)
            showMessage(String(localized: "The torrents could not be imported. Nothing was changed."), error.localizedDescription)
        case let .success(count):
            confirmImport(source, scan: scan, count: count, staging: staging, targets: targets, remote: remote)
        }
    }

    private static func chooseFolder(for source: MigrationSource) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = source.defaultFolder
        panel.message = switch source {
        case .qBittorrent: String(localized: "Choose qBittorrent's data folder, the one with BT_backup in it.")
        case .transmission: String(localized: "Choose Transmission's folder, the one with Torrents and Resume in it.")
        }
        panel.prompt = String(localized: "Choose")
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// The other client must not run: it writes its files as it quits, and
    /// some trackers refuse the same torrent from two clients at once.
    private static func confirmSourceQuit(_ source: MigrationSource) -> Bool {
        while !NSRunningApplication.runningApplications(withBundleIdentifier: source.bundleIdentifier).isEmpty {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(localized: "Quit \(source.name) first.")
            alert.informativeText = String(localized: "It saves its torrents' state as it quits. Do not open it again while Quiltbit seeds the same torrents: some trackers do not allow seeding from two clients at once.")
            alert.addButton(withTitle: String(localized: "Check Again"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return false }
        }
        return true
    }

    private static func confirmImport(_ source: MigrationSource, scan: MigrationSources.Scan, count: Int, staging: URL, targets: ProfileFolders, remote: String?) {
        let summary = summary(of: scan.candidates)
        guard count > 0 else {
            try? FileManager.default.removeItem(at: staging)
            showMessage(String(localized: "There are no torrents to import."), summary)
            return
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Import \(count) torrents from \(source.name)?")
        var text = summary + "\n\n"
        if let remote {
            text += String(localized: "Stop these torrents in qBittorrent at \(remote) before Quiltbit seeds them: some trackers do not allow seeding from two clients at once.") + "\n\n"
        }
        alert.informativeText = text + String(localized: "Quiltbit quits, adds the torrents and opens again. The current torrent list is copied to a backup folder first.")
        alert.addButton(withTitle: String(localized: "Import"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else {
            try? FileManager.default.removeItem(at: staging)
            return
        }
        ConfigurationCommands.restart { processes in
            try MigrationFiles.schedule(.init(source: source, staging: staging.path, targets: targets, processes: processes))
        } onFailure: { error in
            MigrationFiles.cancelPending()
            try? FileManager.default.removeItem(at: staging)
            showMessage(String(localized: "The torrents could not be imported. Nothing was changed."), error.localizedDescription)
        }
    }

    /// One line for each kind of outcome that occurs.
    private static func summary(of candidates: [MigrationCandidate]) -> String {
        var asItWas = 0, filesToCheck = 0, unfinished = 0
        var alreadyAdded = 0, notPrivate = 0, v2 = 0, damaged: [String] = []
        for candidate in candidates {
            switch candidate.outcome {
            case .asItWas: asItWas += 1
            case .filesToCheck: filesToCheck += 1
            case .unfinished: unfinished += 1
            case .skipped(.alreadyAdded): alreadyAdded += 1
            case .skipped(.notPrivate): notPrivate += 1
            case .skipped(.v2): v2 += 1
            case .skipped(.damaged): damaged.append(candidate.name)
            }
        }
        var lines: [String] = []
        if asItWas > 0 {
            lines.append(String(localized: "\(asItWas) keep seeding or downloading as they did, without checking their files again."))
        }
        if filesToCheck > 0 {
            lines.append(String(localized: "\(filesToCheck) have files that are missing or of another size where they were saved: they are added stopped, with the tag “\(MigrationSources.checkTag)”. Move the files there, or use Set Location…, before you start them."))
        }
        if unfinished > 0 {
            lines.append(String(localized: "\(unfinished) were not finished: they are added stopped."))
        }
        if alreadyAdded > 0 {
            lines.append(String(localized: "\(alreadyAdded) are skipped: they are already in Quiltbit."))
        }
        if notPrivate > 0 {
            lines.append(String(localized: "\(notPrivate) are skipped: they are not private torrents."))
        }
        if v2 > 0 {
            lines.append(String(localized: "\(v2) are skipped: BitTorrent v2 torrents cannot be carried over from Transmission."))
        }
        if !damaged.isEmpty {
            let names = damaged.prefix(5).joined(separator: ", ") + (damaged.count > 5 ? "…" : "")
            lines.append(String(localized: "\(damaged.count) are skipped: their files could not be read (\(names))."))
        }
        return lines.map { "• " + $0 }.joined(separator: "\n")
    }

    /// After an import done as this instance started.
    static func showLaunchOutcome() {
        guard let outcome = launchOutcome else { return }
        launchOutcome = nil
        let alert = NSAlert()
        switch outcome {
        case let .imported(source, count, backup):
            alert.messageText = String(localized: "\(count) torrents were imported from \(source.name).")
            alert.informativeText = String(localized: "The previous torrent list is kept in:") + "\n" + backup
        case let .failed(message):
            alert.alertStyle = .warning
            alert.messageText = String(localized: "The torrents could not be imported. Nothing was changed.")
            alert.informativeText = message
        }
        alert.runModal()
    }

    private static func showMessage(_ message: String, _ details: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = details
        alert.runModal()
    }
}

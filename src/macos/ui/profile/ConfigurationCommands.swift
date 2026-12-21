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

/// Export Configuration… and Import Configuration…: the settings and the
/// torrent list in one archive, to keep or to move to another profile.
@MainActor
enum ConfigurationCommands {
    /// What the import done as this instance started came to, shown once
    /// its window is up.
    static var launchOutcome: ConfigurationFiles.Outcome?

    // MARK: Export

    /// Calls back with the archive written, or nil; by default shows it in
    /// the Finder.
    static func exportConfiguration(then completion: @escaping @MainActor (URL?) -> Void = { archive in
        if let archive { NSWorkspace.shared.activateFileViewerSelecting([archive]) }
    }) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.zip]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        panel.nameFieldStringValue = "quiltbit-config_\(formatter.string(from: Date())).zip"
        panel.message = String(localized: "The settings and the torrent list are exported, without the downloaded files.")
        guard panel.runModal() == .OK, let destination = panel.url else {
            completion(nil)
            return
        }
        let folders = ProfileFolders.current
        QBTServiceHub.saveProfile { failure in
            DispatchQueue.main.async {
                if let failure, !confirmExport(despite: failure) {
                    completion(nil)
                    return
                }
                Task {
                    let result = await Task.detached { try ConfigurationFiles.export(folders, to: destination) }.result
                    switch result {
                    case .success:
                        completion(destination)
                    case let .failure(error):
                        showError(String(localized: "The configuration could not be exported."), error.localizedDescription)
                        completion(nil)
                    }
                }
            }
        }
    }

    private static func confirmExport(despite failure: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Some torrents did not save their state in time.")
        alert.informativeText = String(localized: "The export may hold an older state of them.")
        alert.addButton(withTitle: String(localized: "Export Anyway"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: Import

    static func importConfiguration() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.zip]
        panel.message = String(localized: "Choose a configuration exported by Quiltbit.")
        panel.prompt = String(localized: "Import")
        guard panel.runModal() == .OK, let source = panel.url else { return }

        let targets = ProfileFolders.current
        let dataFolder = URL(fileURLWithPath: targets.data)
        // Next to the data, so that it can be moved in place.
        let staging = dataFolder.deletingLastPathComponent().appending(path: dataFolder.lastPathComponent + "_import")
        Task {
            let result = await Task.detached { try ConfigurationFiles.stage(source, in: staging, for: targets) }.result
            switch result {
            case let .failure(error):
                try? FileManager.default.removeItem(at: staging)
                showError(String(localized: "The configuration could not be imported. Nothing was changed."), error.localizedDescription)
            case let .success(staged):
                confirmImport(staged, into: targets)
            }
        }
    }

    private static func confirmImport(_ staged: ConfigurationFiles.Staged, into targets: ProfileFolders) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Replace the current configuration?")
        var text = String(localized: "Quiltbit quits, puts the imported settings and torrent list in place of the current ones and opens again. The current ones are kept in a backup folder next to them.")
        if !staged.keysIntoSource.isEmpty {
            text += "\n\n" + String(localized: "These settings still name the folder you import from: \(staged.keysIntoSource.joined(separator: ", ")).")
        }
        alert.informativeText = text
        alert.addButton(withTitle: String(localized: "Import"))
        alert.addButton(withTitle: String(localized: "Export Current First…"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            restart(toImport: staged, into: targets)
        case .alertSecondButtonReturn:
            exportConfiguration { archive in
                if archive != nil {
                    restart(toImport: staged, into: targets)
                } else {
                    try? FileManager.default.removeItem(at: staged.folder)
                }
            }
        default:
            try? FileManager.default.removeItem(at: staged.folder)
        }
    }

    /// Opens a new instance of the app, which waits for this one and the core
    /// to quit, then puts the configuration in place before the core starts.
    private static func restart(toImport staged: ConfigurationFiles.Staged, into targets: ProfileFolders) {
        restart { processes in
            try ConfigurationFiles.schedule(.init(staging: staged.folder.path, targets: targets, processes: processes))
        } onFailure: { error in
            ConfigurationFiles.cancelPending()
            try? FileManager.default.removeItem(at: staged.folder)
            showError(String(localized: "The configuration could not be imported. Nothing was changed."), error.localizedDescription)
        }
    }

    /// Schedules work for the next instance with the processes that hold the
    /// profile, opens that instance and quits; the new instance waits for
    /// those processes to end.
    static func restart(scheduling schedule: ([Int32]) throws -> Void, onFailure: (Error) -> Void) {
        var processes = [getpid()]
        if QBTRemote.isActive {
            processes.append(QBTServiceHub.coreProcessID)
        }
        do {
            try schedule(processes)
        } catch {
            onFailure(error)
            return
        }
        // Through open(1), which outlives this process: the new instance
        // finishes launching only once this one has quit, so NSWorkspace
        // would not report back before then.
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        // The options that pick the profile, as the core gets them.
        let arguments = CommandLine.arguments.dropFirst().filter {
            $0.hasPrefix("--profile") || $0.hasPrefix("--configuration") || $0 == "--relative-fastresume"
        }
        open.arguments = ["-n", Bundle.main.bundleURL.path] + (arguments.isEmpty ? [] : ["--args"] + arguments)
        do {
            try open.run()
        } catch {
            onFailure(error)
            return
        }
        if QBTRemote.isActive {
            // Stopped for good: the new instance starts another core.
            QBTRemote.onDisconnect = nil
            QBTServiceHub.shutDownCore()
        }
        AppDelegate.shared.terminateForRestart()
    }

    /// After an import done as this instance started.
    static func showLaunchOutcome() {
        guard let outcome = launchOutcome else { return }
        launchOutcome = nil
        let alert = NSAlert()
        switch outcome {
        case let .imported(backups):
            alert.messageText = String(localized: "The configuration was imported.")
            if !backups.isEmpty {
                alert.informativeText = String(localized: "The previous configuration is kept in:") + "\n" + backups.joined(separator: "\n")
            }
        case let .failed(message):
            alert.alertStyle = .warning
            alert.messageText = String(localized: "The configuration could not be imported. Nothing was changed.")
            alert.informativeText = message
        }
        alert.runModal()
    }

    private static func showError(_ message: String, _ details: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = details
        alert.runModal()
    }
}

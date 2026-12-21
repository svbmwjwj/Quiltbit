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
import notify
import QBTBridge

/// The app's side of the hang watch (QBTHangWatch), whose log is
/// logs/ui-hangs.log in the core's data folder: the user's last actions,
/// for the entry of a hang that follows, and what opening a torrent and
/// Quick Look open, to tell this app's hangs from the opened app's. Holds
/// file names, never folders.
@MainActor
enum HangLog {
    private static var debugTokens: [Int32] = []

    static func start() {
        let folder = URL(fileURLWithPath: QBTServiceHub.dataFolderPath, isDirectory: true).appending(path: "logs")
        QBTHangWatch.start(withLogFolder: folder.path)
        note("launch")
        if CoreLauncher.isTestBuild {
            registerDebugHooks()
        }
    }

    static func note(_ action: String) {
        QBTHangWatch.noteAction(action)
    }

    static func noteSelection(_ torrents: [TorrentItem]) {
        switch torrents.count {
        case 0: note("select: none")
        case 1: note("select: \(describe(torrents[0]))")
        default: note("select: \(torrents.count) torrents, \(size(torrents.reduce(0) { $0 + $1.size })) in all")
        }
    }

    /// Before the torrent's content is opened, with the app given or the
    /// default one.
    static func logOpen(_ url: URL, of torrent: TorrentItem, with app: URL? = nil) {
        let target = app ?? NSWorkspace.shared.urlForApplication(toOpen: url)
        let name = target.map { $0.deletingPathExtension().lastPathComponent } ?? "no app"
        QBTHangWatch.logEvent("open: \(kind(of: url)) “\(url.lastPathComponent)” of \(describe(torrent)), with \(name)")
    }

    static func logQuickLook(_ urls: [URL], following: Bool) {
        let what = urls.prefix(3).map { url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { ", \(self.size(Int64($0)))" } ?? ""
            return "\(kind(of: url)) “\(url.lastPathComponent)”\(size)"
        }.joined(separator: "; ")
        let verb = following ? "follows the selection to" : "opens on"
        QBTHangWatch.logEvent("quick look \(verb) \(urls.count) item(s): \(what)")
    }

    private static func kind(of url: URL) -> String {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { return "missing" }
        return isFolder.boolValue ? "folder" : "file"
    }

    private static func describe(_ torrent: TorrentItem) -> String {
        let progress = String(format: "%.1f%%", torrent.progress * 100)
        return "torrent \(stateName(torrent.state)), \(size(torrent.size)), \(progress)"
    }

    private static func size(_ bytes: Int64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
    }

    private static let stateNames = [
        "unknown", "forced downloading", "downloading", "forced downloading metadata", "downloading metadata",
        "stalled downloading", "forced uploading", "uploading", "stalled uploading", "checking resume data",
        "queued downloading", "queued uploading", "checking uploading", "checking downloading", "stopped downloading",
        "stopped uploading", "moving", "missing files", "error",
    ]

    private static func stateName(_ state: QBTTorrentState) -> String {
        let index = state.rawValue + 1
        return stateNames.indices.contains(index) ? stateNames[index] : "state \(state.rawValue)"
    }

    // MARK: Test builds

    /// Hangs on demand, to test the log: in a test build only, by
    /// `notifyutil -p <bundle ID>.debug.hang-main` or `.debug.hang-core`.
    private static func registerDebugHooks() {
        let prefix = Bundle.main.bundleIdentifier ?? ""
        register("\(prefix).debug.hang-main") {
            note("debug: block the main thread for 2.5 s")
            Thread.sleep(forTimeInterval: 2.5)
        }
        register("\(prefix).debug.hang-core") {
            note("debug: wait 2.5 s for a simulated call to the core")
            QBTHangWatch.simulateCoreCall(forSeconds: 2.5)
        }
    }

    private static func register(_ name: String, _ action: @escaping @MainActor () -> Void) {
        var token: Int32 = 0
        let status = notify_register_dispatch(name, &token, .main) { _ in
            MainActor.assumeIsolated { action() }
        }
        if status == NOTIFY_STATUS_OK {
            debugTokens.append(token)
        }
    }
}

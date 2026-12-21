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

/// The torrents of another client, written as the core's files into a
/// staging folder, then added to the profile's BT_backup as the next instance
/// starts, before its core does. The core reads BT_backup only as it starts.
enum MigrationFiles {
    private static let backupName = "BT_backup"
    private static let categoriesName = "categories.json"

    /// Writes the candidates to import into `staging`, which is replaced;
    /// returns how many.
    static func stage(_ scan: MigrationSources.Scan, in staging: URL) throws -> Int {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: staging)
        let backup = staging.appending(path: backupName, directoryHint: .isDirectory)
        try fileManager.createDirectory(at: backup, withIntermediateDirectories: true)
        var count = 0
        for candidate in scan.candidates {
            if case .skipped = candidate.outcome { continue }
            try candidate.metadata.write(to: backup.appending(path: candidate.torrentID + ".torrent"))
            try candidate.resumeData.write(to: backup.appending(path: candidate.torrentID + ".fastresume"))
            count += 1
        }
        if !scan.categories.isEmpty {
            try scan.categories.write(to: staging.appending(path: categoriesName))
        }
        return count
    }

    // MARK: Putting it in place

    /// An import waiting for this app and its core to quit.
    struct Pending: Codable {
        var source: MigrationSource
        var staging: String
        var targets: ProfileFolders
        var processes: [Int32]
    }

    enum Outcome {
        case imported(source: MigrationSource, count: Int, backup: String)
        case failed(String)
    }

    private static let pendingKey = "Migration/PendingImport"

    static func schedule(_ pending: Pending) throws {
        UserDefaults.standard.set(try JSONEncoder().encode(pending), forKey: pendingKey)
    }

    static func cancelPending() {
        UserDefaults.standard.removeObject(forKey: pendingKey)
    }

    /// Before the core starts: copies BT_backup and categories.json aside,
    /// then adds the staged torrents that are not there yet and the
    /// categories that are missing. A torrent is added whole or not at all.
    static func applyPending() -> Outcome? {
        let defaults = UserDefaults.standard
        guard let encoded = defaults.data(forKey: pendingKey) else { return nil }
        defaults.removeObject(forKey: pendingKey)
        guard let pending = try? JSONDecoder().decode(Pending.self, from: encoded) else { return nil }
        let fileManager = FileManager.default
        let staging = URL(fileURLWithPath: pending.staging)
        defer { try? fileManager.removeItem(at: staging) }

        // The core saves its torrents before it exits.
        let deadline = Date.now.addingTimeInterval(180)
        while pending.processes.contains(where: { kill($0, 0) == 0 }), Date.now < deadline {
            usleep(250_000)
        }
        guard !pending.processes.contains(where: { kill($0, 0) == 0 }) else {
            return .failed(String(localized: "Quiltbit did not quit in time."))
        }

        let data = URL(fileURLWithPath: pending.targets.data, isDirectory: true)
        let config = URL(fileURLWithPath: pending.targets.config, isDirectory: true)
        let target = data.appending(path: backupName, directoryHint: .isDirectory)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let backup = data.deletingLastPathComponent().appending(path: data.lastPathComponent + "_bak_" + formatter.string(from: Date()))
        do {
            try fileManager.createDirectory(at: backup, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: target.path) {
                try ConfigurationFiles.copyTree(target, to: backup.appending(path: backupName))
            }
            let categories = config.appending(path: categoriesName)
            if fileManager.fileExists(atPath: categories.path) {
                try fileManager.copyItem(at: categories, to: backup.appending(path: categoriesName))
            }
            try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
        } catch {
            return .failed(error.localizedDescription)
        }

        var count = 0
        let staged = staging.appending(path: backupName)
        let names = (try? fileManager.contentsOfDirectory(atPath: staged.path)) ?? []
        for name in names where name.hasSuffix(".fastresume") {
            let stem = String(name.dropLast(".fastresume".count))
            let torrent = target.appending(path: stem + ".torrent")
            let resume = target.appending(path: name)
            guard !fileManager.fileExists(atPath: torrent.path), !fileManager.fileExists(atPath: resume.path) else { continue }
            do {
                try fileManager.moveItem(at: staged.appending(path: stem + ".torrent"), to: torrent)
                // The core loads a torrent by its .fastresume file: last.
                try fileManager.moveItem(at: staged.appending(path: name), to: resume)
                count += 1
            } catch {
                try? fileManager.removeItem(at: torrent)
            }
        }
        mergeCategories(from: staging.appending(path: categoriesName), into: config.appending(path: categoriesName))
        return .imported(source: pending.source, count: count, backup: backup.path)
    }

    /// Adds the categories that `target` lacks. The core makes up any that
    /// is still missing, without its folders.
    private static func mergeCategories(from source: URL, into target: URL) {
        guard let sourceData = try? Data(contentsOf: source),
              let added = try? JSONSerialization.jsonObject(with: sourceData) as? [String: Any]
        else { return }
        var categories: [String: Any] = [:]
        if let targetData = try? Data(contentsOf: target) {
            guard let current = try? JSONSerialization.jsonObject(with: targetData) as? [String: Any] else { return }
            categories = current
        }
        categories.merge(added) { current, _ in current }
        guard let data = try? JSONSerialization.data(withJSONObject: categories, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: target, options: .atomic)
    }
}

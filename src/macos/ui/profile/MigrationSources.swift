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
import Foundation
import QBTBridge

/// Another client whose torrents can be imported, and where it keeps them.
enum MigrationSource: String, Codable, Sendable {
    case qBittorrent, transmission

    var name: String {
        switch self {
        case .qBittorrent: "qBittorrent"
        case .transmission: "Transmission"
        }
    }

    var bundleIdentifier: String {
        switch self {
        case .qBittorrent: "org.qbittorrent.qBittorrent"
        case .transmission: "org.m0k.transmission"
        }
    }

    /// The folder with the torrents, as the client keeps it without a custom
    /// profile.
    var defaultFolder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        switch self {
        case .qBittorrent: return support.appending(path: "qBittorrent", directoryHint: .isDirectory)
        case .transmission: return support.appending(path: "Transmission", directoryHint: .isDirectory)
        }
    }
}

/// A torrent of the other client, read and checked against this profile.
struct MigrationCandidate: Sendable {
    enum Outcome: Sendable {
        /// Imported as it was in the other client.
        case asItWas
        /// Imported stopped: its files are missing or differ.
        case filesToCheck
        /// Imported stopped: Transmission had not finished it.
        case unfinished
        case skipped(SkipReason)
    }

    enum SkipReason: Sendable {
        case alreadyAdded, notPrivate, v2, damaged
    }

    var name: String
    var torrentID: String
    var outcome: Outcome
    /// The .torrent and .fastresume files to write, when not skipped.
    var metadata = Data()
    var resumeData = Data()
    var category = ""
}

/// Reads the other client's torrents. Not on the main thread: it reads every
/// torrent's files' sizes.
enum MigrationSources {
    struct Scan: Sendable {
        var candidates: [MigrationCandidate]
        /// The categories of qBittorrent that the imported torrents use, as a
        /// categories.json object; empty when there are none.
        var categories = Data()
    }

    enum Failure: LocalizedError {
        case noTorrents(MigrationSource, String)
        case databaseStorage
        case targetDatabaseStorage

        var errorDescription: String? {
            switch self {
            case let .noTorrents(source, folder):
                String(localized: "No \(source.name) torrents were found in \(folder).")
            case .databaseStorage:
                String(localized: "qBittorrent keeps its torrents in a database (torrents.db). In qBittorrent, set Advanced > Resume data storage type to Fastresume files, quit and open it again, then import.")
            case .targetDatabaseStorage:
                String(localized: "Quiltbit keeps its torrents in a database (torrents.db), which import does not support.")
            }
        }
    }

    /// The tag that marks torrents imported stopped because their files are
    /// missing or differ.
    static var checkTag: String { String(localized: "Check After Migration") }

    static func scan(_ source: MigrationSource, folder: URL, targets: ProfileFolders, allowPublic: Bool = false) throws -> Scan {
        let existing = try torrentIDs(in: targets)
        switch source {
        case .qBittorrent: return try scanQBittorrent(folder, existing: existing, allowPublic: allowPublic)
        case .transmission: return try scanTransmission(folder, existing: existing, allowPublic: allowPublic)
        }
    }

    /// The IDs of the torrents already in the profile; throws when the
    /// profile keeps them in a database, which import cannot add to.
    static func torrentIDs(in targets: ProfileFolders) throws -> Set<String> {
        let targetSettings = (try? String(contentsOf: URL(fileURLWithPath: targets.config).appending(path: "qBittorrent.ini"), encoding: .utf8)) ?? ""
        if targetSettings.range(of: #"ResumeDataStorageType\s*=\s*SQLite"#, options: .regularExpression) != nil {
            throw Failure.targetDatabaseStorage
        }
        return Set(((try? FileManager.default.contentsOfDirectory(atPath: targets.data + "/BT_backup")) ?? [])
            .filter { $0.hasSuffix(".torrent") }.map { String($0.dropLast(".torrent".count)).lowercased() })
    }

    // MARK: qBittorrent

    private static func scanQBittorrent(_ folder: URL, existing: Set<String>, allowPublic: Bool) throws -> Scan {
        // The data folder, or BT_backup itself.
        var data = folder
        if folder.lastPathComponent == "BT_backup" { data = folder.deletingLastPathComponent() }
        let backup = data.appending(path: "BT_backup", directoryHint: .isDirectory)
        let fileManager = FileManager.default
        let names = (try? fileManager.contentsOfDirectory(atPath: backup.path)) ?? []
        let resumeFiles = names.filter { $0.hasSuffix(".fastresume") }
        if resumeFiles.isEmpty {
            if fileManager.fileExists(atPath: data.appending(path: "torrents.db").path) { throw Failure.databaseStorage }
            throw Failure.noTorrents(.qBittorrent, data.path)
        }
        var candidates: [MigrationCandidate] = []
        for resumeName in resumeFiles.sorted() {
            let stem = String(resumeName.dropLast(".fastresume".count))
            guard let resume = try? Data(contentsOf: backup.appending(path: resumeName)),
                  let metadata = try? Data(contentsOf: backup.appending(path: stem + ".torrent")),
                  let torrent = try? QBTMigration.torrent(fromQBittorrentMetadata: metadata, resumeData: resume)
            else {
                candidates.append(MigrationCandidate(name: stem, torrentID: stem, outcome: .skipped(.damaged)))
                continue
            }
            candidates.append(candidate(torrent, existing: existing, stopsUnfinished: false, category: torrent.category, tags: torrent.tags, stopped: nil, allowPublic: allowPublic))
        }
        // categories.json: next to data/ in a custom profile, or in the
        // standard settings folder.
        let used = Set(candidates.map(\.category).filter { !$0.isEmpty })
        let customProfile = data.deletingLastPathComponent().appending(path: "config/categories.json")
        let standard = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appending(path: "Preferences/qBittorrent/categories.json")
        let file = fileManager.fileExists(atPath: customProfile.path) ? customProfile : standard
        var categories = Data()
        if let json = try? Data(contentsOf: file),
           let all = try? JSONSerialization.jsonObject(with: json) as? [String: Any] {
            let usedCategories = all.filter { used.contains($0.key) }
            if !usedCategories.isEmpty, let data = try? JSONSerialization.data(withJSONObject: usedCategories) {
                categories = data
            }
        }
        return Scan(candidates: candidates, categories: categories)
    }

    // MARK: Transmission

    private static func scanTransmission(_ folder: URL, existing: Set<String>, allowPublic: Bool) throws -> Scan {
        let fileManager = FileManager.default
        func subfolder(_ names: [String]) -> URL? {
            names.map { folder.appending(path: $0, directoryHint: .isDirectory) }.first { fileManager.fileExists(atPath: $0.path) }
        }
        guard let torrents = subfolder(["Torrents", "torrents"]), let resumes = subfolder(["Resume", "resume"]) else {
            throw Failure.noTorrents(.transmission, folder.path)
        }
        let names = ((try? fileManager.contentsOfDirectory(atPath: torrents.path)) ?? []).filter { $0.hasSuffix(".torrent") }
        guard !names.isEmpty else { throw Failure.noTorrents(.transmission, folder.path) }
        let history = transmissionHistory(folder)
        let groups = transmissionGroups()
        var candidates: [MigrationCandidate] = []
        for name in names.sorted() {
            let stem = String(name.dropLast(".torrent".count))
            guard let metadata = try? Data(contentsOf: torrents.appending(path: name)),
                  let resume = try? Data(contentsOf: resumes.appending(path: stem + ".resume")),
                  let torrent = try? QBTMigration.torrent(fromTransmissionMetadata: metadata, resumeData: resume)
            else {
                candidates.append(MigrationCandidate(name: stem, torrentID: stem, outcome: .skipped(.damaged)))
                continue
            }
            // The app's own record: whether it runs, and its group.
            let entry = history[torrent.torrentID]
            let category = (entry?["GroupValue"] as? Int).flatMap { groups[$0] } ?? ""
            // Waiting in Transmission's queue counts as running.
            let stopped = (entry?["Active"] as? Bool).map { !$0 && !((entry?["WaitToStart"] as? Bool) ?? false) }
            candidates.append(candidate(torrent, existing: existing, stopsUnfinished: true, category: category, tags: torrent.tags, stopped: stopped, allowPublic: allowPublic))
        }
        return Scan(candidates: candidates)
    }

    /// Transfers.plist of Transmission for macOS, by info hash.
    private static func transmissionHistory(_ folder: URL) -> [String: [String: Any]] {
        guard let data = try? Data(contentsOf: folder.appending(path: "Transfers.plist")),
              let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]]
        else { return [:] }
        var history: [String: [String: Any]] = [:]
        for entry in list {
            if let hash = entry["TorrentHash"] as? String { history[hash.lowercased()] = entry }
        }
        return history
    }

    /// The names of Transmission for macOS's groups, by index. Groups saved
    /// with an old rule, an archived predicate, are not read.
    private static func transmissionGroups() -> [Int: String] {
        guard let data = CFPreferencesCopyAppValue("GroupDicts" as CFString, "org.m0k.transmission" as CFString) as? Data,
              let decoded = try? NSKeyedUnarchiver.unarchivedObject(ofClasses: [NSArray.self, NSMutableArray.self, NSDictionary.self,
                  NSMutableDictionary.self, NSNumber.self, NSString.self, NSColor.self], from: data) as? [[String: Any]]
        else { return [:] }
        var groups: [Int: String] = [:]
        for group in decoded {
            if let index = group["Index"] as? Int, let name = group["Name"] as? String { groups[index] = name }
        }
        return groups
    }

    // MARK: Checking

    /// `filesMissing`: the other client could not find the files either.
    static func candidate(_ torrent: QBTMigrationTorrent, existing: Set<String>, stopsUnfinished: Bool,
                          category: String, tags: [String], stopped: Bool?, filesMissing: Bool = false, allowPublic: Bool = false) -> MigrationCandidate {
        var candidate = MigrationCandidate(name: torrent.name, torrentID: torrent.torrentID, outcome: .asItWas, category: category)
        if existing.contains(torrent.torrentID.lowercased()) {
            candidate.outcome = .skipped(.alreadyAdded)
        } else if !allowPublic, !torrent.isPrivate {
            // In PT mode Quiltbit would remove it as it loads.
            candidate.outcome = .skipped(.notPrivate)
        } else if stopsUnfinished, torrent.hasV2 {
            // Transmission keeps no v2 hash trees to carry over.
            candidate.outcome = .skipped(.v2)
        } else if filesMissing || !filesPresent(torrent) {
            candidate.outcome = .filesToCheck
        } else if stopsUnfinished, !torrent.isComplete {
            candidate.outcome = .unfinished
        }
        if case .skipped = candidate.outcome { return candidate }

        var resumeTags = tags
        var isStopped = stopped ?? torrent.isStopped
        if case .filesToCheck = candidate.outcome {
            isStopped = true
            if !resumeTags.contains(checkTag) { resumeTags.append(checkTag) }
        } else if case .unfinished = candidate.outcome {
            isStopped = true
        }
        candidate.metadata = torrent.metadata
        candidate.resumeData = torrent.resumeData(stopped: isStopped, category: category, tags: resumeTags)
        return candidate
    }

    /// Whether the data the torrent has is where it says: for a finished
    /// torrent, each wanted file at its size; for an unfinished one, its top
    /// file or folder, since a file it has no piece of may not exist yet; for
    /// one with nothing downloaded, nothing.
    private static func filesPresent(_ torrent: QBTMigrationTorrent) -> Bool {
        guard torrent.hasPieces else { return true }
        let folder = URL(fileURLWithPath: torrent.dataPath, isDirectory: true)
        guard torrent.isComplete else {
            guard let top = torrent.filePaths.first?.split(separator: "/").first else { return true }
            return FileManager.default.fileExists(atPath: folder.appending(path: String(top)).path)
        }
        for (path, size) in zip(torrent.filePaths, torrent.fileSizes) {
            let file = folder.appending(path: path)
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true, Int64(values.fileSize ?? -1) == size.int64Value
            else { return false }
        }
        return true
    }
}

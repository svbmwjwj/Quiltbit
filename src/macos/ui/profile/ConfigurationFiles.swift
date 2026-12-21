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
import QBTBridge

/// The profile's folders for settings and for the core's data, as the core
/// reports them.
struct ProfileFolders: Codable, Sendable {
    var config: String
    var data: String

    @MainActor
    static var current: ProfileFolders {
        ProfileFolders(config: QBTServiceHub.configFolderPath, data: QBTServiceHub.dataFolderPath)
    }
}

/// The files of a configuration archive: manifest.json, and config/ and
/// data/ with the contents of the profile's folders, zipped.
enum ConfigurationFiles {
    struct Manifest: Codable {
        static let currentFormat = 1

        var format: Int
        var version: String
        var build: String
        var exported: Date
        /// Where the files came from, to tell settings that still point there.
        var configFolder: String
        var dataFolder: String
    }

    enum Failure: LocalizedError {
        case notArchive
        case notConfiguration
        case newerFormat
        case noSettings
        case damaged(String)
        case tool(String)

        var errorDescription: String? {
            switch self {
            case .notArchive:
                String(localized: "The file is not a zip archive, or it is damaged.")
            case .notConfiguration:
                String(localized: "The archive is not a configuration exported by Quiltbit.")
            case .newerFormat:
                String(localized: "The configuration was exported by a newer version of Quiltbit.")
            case .noSettings:
                String(localized: "The settings file, qBittorrent.ini, is missing or empty.")
            case let .damaged(name):
                String(localized: "\(name) is damaged.")
            case let .tool(message):
                message
            }
        }
    }

    private static let manifestName = "manifest.json"
    private static let settingsName = "qBittorrent.ini"
    /// Written anew: the logs, and the IP geolocation database, downloaded again.
    private static let skippedData: Set<String> = ["logs", "GeoDB"]

    // MARK: Export

    /// Writes an archive of the profile's settings and data to `destination`:
    /// not the logs, the downloaded files or what can be downloaded again.
    static func export(_ folders: ProfileFolders, to destination: URL) throws {
        let fileManager = FileManager.default
        let work = try workFolder(near: destination.deletingLastPathComponent())
        defer { try? fileManager.removeItem(at: work) }
        let root = work.appending(path: "configuration", directoryHint: .isDirectory)
        try copyTree(URL(fileURLWithPath: folders.config), to: root.appending(path: "config"))
        try copyTree(URL(fileURLWithPath: folders.data), to: root.appending(path: "data"), skipping: skippedData)
        let info = Bundle.main.infoDictionary ?? [:]
        let manifest = Manifest(format: Manifest.currentFormat,
                                version: info["CFBundleShortVersionString"] as? String ?? "",
                                build: info["CFBundleVersion"] as? String ?? "",
                                exported: Date(), configFolder: folders.config, dataFolder: folders.data)
        try encoder().encode(manifest).write(to: root.appending(path: manifestName))

        let archive = work.appending(path: "configuration.zip")
        try ditto(["-c", "-k", "--norsrc", root.path, archive.path])
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: archive, to: destination)
    }

    // MARK: Import

    /// A configuration copied into `folder`, as config/ and data/, and checked.
    struct Staged: Sendable {
        var folder: URL
        /// Settings that still point into the folders the configuration came
        /// from, as "Section/Key".
        var keysIntoSource: [String]
    }

    /// Extracts an exported archive into `staging`, which is replaced, and
    /// checks it.
    static func stage(_ archive: URL, in staging: URL, for targets: ProfileFolders) throws -> Staged {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: staging)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        let extracted = staging.appending(path: "extracted")
        do {
            try ditto(["-x", "-k", archive.path, extracted.path])
        } catch {
            throw Failure.notArchive
        }
        // An archive made with the folder in it, rather than its contents.
        let contents = (try? fileManager.contentsOfDirectory(at: extracted, includingPropertiesForKeys: nil)) ?? []
        let root = fileManager.fileExists(atPath: extracted.appending(path: manifestName).path)
            ? extracted : (contents.count == 1 ? contents[0] : extracted)
        guard let manifest = try? readManifest(in: root) else { throw Failure.notConfiguration }
        guard manifest.format <= Manifest.currentFormat else { throw Failure.newerFormat }
        guard isDirectory(root.appending(path: "config")), isDirectory(root.appending(path: "data")) else {
            throw Failure.notConfiguration
        }
        try fileManager.moveItem(at: root.appending(path: "config"), to: staging.appending(path: "config"))
        try fileManager.moveItem(at: root.appending(path: "data"), to: staging.appending(path: "data"))
        try fileManager.removeItem(at: extracted)
        try check(staging)

        var sourceFolders = [manifest.configFolder, manifest.dataFolder]
        // A profile given with --profile keeps them in one folder, as config/ and data/.
        let config = URL(fileURLWithPath: manifest.configFolder)
        let data = URL(fileURLWithPath: manifest.dataFolder)
        if config.lastPathComponent == "config", data.lastPathComponent == "data",
           config.deletingLastPathComponent() == data.deletingLastPathComponent() {
            sourceFolders.append(config.deletingLastPathComponent().path)
        }
        let targetFolders = [targets.config, targets.data].map { $0.lowercased() }
        sourceFolders = sourceFolders.filter { !$0.isEmpty && !targetFolders.contains($0.lowercased()) }
        let settings = try String(contentsOf: staging.appending(path: "config/\(settingsName)"), encoding: .utf8)
        return Staged(folder: staging, keysIntoSource: keys(in: settings, pointingInto: sourceFolders))
    }

    /// The settings must be there, and the torrents' files whole enough to
    /// be bencoded dictionaries.
    private static func check(_ staging: URL) throws {
        let settings = staging.appending(path: "config/\(settingsName)")
        guard let text = try? String(contentsOf: settings, encoding: .utf8),
              text.split(whereSeparator: \.isNewline).contains(where: { $0.hasPrefix("[") })
        else { throw Failure.noSettings }
        let resumeData = staging.appending(path: "data/BT_backup")
        let files = (try? FileManager.default.contentsOfDirectory(at: resumeData, includingPropertiesForKeys: nil)) ?? []
        for file in files where ["fastresume", "torrent"].contains(file.pathExtension) {
            guard let handle = try? FileHandle(forReadingFrom: file),
                  let first = try? handle.read(upToCount: 1), first == Data("d".utf8)
            else { throw Failure.damaged(file.lastPathComponent) }
            try? handle.close()
        }
    }

    /// The keys of INI `text` whose values name a path inside `folders`.
    private static func keys(in text: String, pointingInto folders: [String]) -> [String] {
        guard !folders.isEmpty else { return [] }
        let prefixes = folders.map { $0.lowercased() }
        var section = ""
        var found: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("["), line.hasSuffix("]") {
                section = String(line.dropFirst().dropLast())
                continue
            }
            guard let equals = line.firstIndex(of: "=") else { continue }
            let value = line[line.index(after: equals)...].lowercased()
            if prefixes.contains(where: { value.contains($0) }) {
                found.append(section + "/" + line[..<equals])
            }
        }
        return found
    }

    // MARK: Putting it in place

    /// An import waiting for this app and its core to quit; done as the next
    /// instance starts.
    struct Pending: Codable {
        var staging: String
        var targets: ProfileFolders
        /// The processes that hold the profile.
        var processes: [Int32]
    }

    enum Outcome {
        case imported(backups: [String])
        case failed(String)
    }

    private static let pendingKey = "Configuration/PendingImport"

    static func schedule(_ pending: Pending) throws {
        UserDefaults.standard.set(try JSONEncoder().encode(pending), forKey: pendingKey)
    }

    static func cancelPending() {
        UserDefaults.standard.removeObject(forKey: pendingKey)
    }

    /// Before the core starts: moves the current settings and data aside,
    /// next to them, and the staged ones in their place. On failure the
    /// current ones are left as they were.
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

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        var done: [(from: URL, to: URL)] = []
        var backups: [String] = []
        do {
            for (target, name) in [(pending.targets.config, "config"), (pending.targets.data, "data")] {
                let targetURL = URL(fileURLWithPath: target)
                if fileManager.fileExists(atPath: target) {
                    let backup = targetURL.deletingLastPathComponent().appending(path: targetURL.lastPathComponent + "_bak_" + stamp)
                    try fileManager.moveItem(at: targetURL, to: backup)
                    done.append((targetURL, backup))
                    backups.append(backup.path)
                }
                try fileManager.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                let staged = staging.appending(path: name)
                try fileManager.moveItem(at: staged, to: targetURL)
                done.append((staged, targetURL))
            }
        } catch {
            for move in done.reversed() {
                try? fileManager.moveItem(at: move.to, to: move.from)
            }
            return .failed(error.localizedDescription)
        }
        return .imported(backups: backups)
    }

    // MARK: Files

    /// A new empty folder on the volume of `folder`, for files to be moved
    /// from.
    static func workFolder(near folder: URL) throws -> URL {
        let fileManager = FileManager.default
        if let url = try? fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: folder, create: true) {
            return url
        }
        let url = fileManager.temporaryDirectory.appending(path: UUID().uuidString)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Copies the folders and regular files in `source` to `destination`,
    /// except the folders `skipped` (paths in `source`), the core's lock file
    /// and settings files it was in the middle of writing.
    static func copyTree(_ source: URL, to destination: URL, skipping skipped: Set<String> = []) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        var failure: Error?
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey]
        guard let items = fileManager.enumerator(at: source, includingPropertiesForKeys: keys, errorHandler: { _, error in
            failure = error
            return false
        }) else { throw Failure.notConfiguration }
        let depth = source.standardizedFileURL.pathComponents.count
        for case let item as URL in items {
            let relative = item.standardizedFileURL.pathComponents.dropFirst(depth).joined(separator: "/")
            let name = item.lastPathComponent
            let values = try item.resourceValues(forKeys: Set(keys))
            if values.isDirectory == true {
                if skipped.contains(relative) {
                    items.skipDescendants()
                    continue
                }
                try fileManager.createDirectory(at: destination.appending(path: relative), withIntermediateDirectories: true)
            } else if values.isRegularFile == true, name != "lockfile", !name.hasSuffix("_new.ini") {
                try fileManager.copyItem(at: item, to: destination.appending(path: relative))
            }
        }
        if let failure { throw failure }
    }

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }

    private static func readManifest(in folder: URL) throws -> Manifest {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Manifest.self, from: Data(contentsOf: folder.appending(path: manifestName)))
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static func ditto(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = arguments
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        let message = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Failure.tool(String(decoding: message, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

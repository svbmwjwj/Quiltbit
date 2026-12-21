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

/// qBittorrent's Web API, as far as reading its torrents goes. Exporting a
/// torrent's .torrent file needs API 2.8.11, qBittorrent 4.5.
struct QBittorrentWebAPI: Sendable {
    enum Failure: LocalizedError {
        case badAddress
        case loginRefused
        case banned
        case tooOld(String)
        case status(Int)

        var errorDescription: String? {
            switch self {
            case .badAddress:
                String(localized: "Enter the address of qBittorrent's Web UI, such as http://192.168.1.10:8080.")
            case .loginRefused:
                String(localized: "qBittorrent refused the username or password.")
            case .banned:
                String(localized: "qBittorrent has banned this computer for too many failed logins. Try again later.")
            case let .tooOld(version):
                String(localized: "This qBittorrent's Web API is version \(version); importing needs qBittorrent 4.5 or later.")
            case let .status(code):
                String(localized: "qBittorrent answered with HTTP status \(code).")
            }
        }
    }

    private static let minimumVersion = [2, 8, 11]

    let base: URL
    private let session: URLSession

    /// `address` may leave out http://.
    init(address: String) throws {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "http://" + text }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host() != nil else {
            throw Failure.badAddress
        }
        base = url
        // Its own cookies, for the session ID, kept only in memory.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        session = URLSession(configuration: configuration)
    }

    func logIn(username: String, password: String) async throws {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        func encoded(_ value: String) -> String { value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        var request = request(for: "auth/login")
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("username=\(encoded(username))&password=\(encoded(password))".utf8)
        let (data, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        // Up to qBittorrent 5.0 a refused login is "Fails." with status 200;
        // since, status 401. A login that works answers "Ok." with 200, or
        // nothing with 204.
        if code == 403 { throw Failure.banned }
        if code == 401 { throw Failure.loginRefused }
        guard (200..<300).contains(code) else { throw Failure.status(code) }
        guard String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) != "Fails." else {
            throw Failure.loginRefused
        }
        let version = String(decoding: try await get("app/webapiVersion"), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = version.split(separator: ".").map { Int($0) ?? 0 }
        guard parts.lexicographicallyPrecedes(Self.minimumVersion) == false else { throw Failure.tooOld(version) }
    }

    func get(_ method: String, hash: String? = nil) async throws -> Data {
        var request = request(for: method)
        if let hash, var components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false) {
            components.queryItems = [URLQueryItem(name: "hash", value: hash)]
            request.url = components.url
        }
        let (data, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw Failure.status(code) }
        return data
    }

    func json<Value>(_ method: String, hash: String? = nil, as type: Value.Type) async throws -> Value {
        guard let value = try JSONSerialization.jsonObject(with: try await get(method, hash: hash)) as? Value else {
            throw Failure.status(200)
        }
        return value
    }

    /// The Web UI wants Referer and Origin to match the address asked.
    private func request(for method: String) -> URLRequest {
        var request = URLRequest(url: base.appending(path: "api/v2/" + method))
        request.setValue(base.absoluteString, forHTTPHeaderField: "Referer")
        var origin = URLComponents()
        origin.scheme = base.scheme
        origin.host = base.host()
        origin.port = base.port
        request.setValue(origin.string, forHTTPHeaderField: "Origin")
        return request
    }
}

/// The torrents of qBittorrent on the local network or on this Mac, read
/// through its Web API, checked as those read from its folder are. Its save
/// paths are taken as they are: a torrent whose files are not at the same
/// path here is added stopped, to be pointed at them with Set Location….
enum MigrationRemote {
    static func scan(address: String, username: String, password: String, targets: ProfileFolders,
                     allowPublic: Bool = false, progress: @escaping @Sendable (Int, Int) -> Void) async throws -> MigrationSources.Scan {
        let existing = try MigrationSources.torrentIDs(in: targets)
        let api = try QBittorrentWebAPI(address: address)
        try await api.logIn(username: username, password: password)
        let torrents = try await api.json("torrents/info", as: [[String: Any]].self).map(Item.init)
        let total = torrents.count
        progress(0, total)

        var candidates: [MigrationCandidate] = []
        // A few at a time: each takes three requests.
        try await withThrowingTaskGroup(of: MigrationCandidate.self) { group in
            var next = 0
            func addTask() {
                let item = torrents[next]
                next += 1
                group.addTask { await candidate(item.values, api: api, existing: existing, allowPublic: allowPublic) }
            }
            while next < min(4, total) { addTask() }
            while let candidate = try await group.next() {
                candidates.append(candidate)
                progress(candidates.count, total)
                if next < total { addTask() }
            }
        }
        candidates.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return MigrationSources.Scan(candidates: candidates)
    }

    private static func candidate(_ item: [String: Any], api: QBittorrentWebAPI, existing: Set<String>, allowPublic: Bool) async -> MigrationCandidate {
        let hash = item["hash"] as? String ?? ""
        let name = item["name"] as? String ?? hash
        let damaged = MigrationCandidate(name: name, torrentID: hash, outcome: .skipped(.damaged))
        guard !hash.isEmpty,
              let metadata = try? await api.get("torrents/export", hash: hash),
              let files = try? await api.json("torrents/files", hash: hash, as: [[String: Any]].self),
              let pieceStates = try? await api.json("torrents/pieceStates", hash: hash, as: [Int].self)
        else { return damaged }

        let state = QBTMigrationRemoteState()
        // Where the files are now: the download folder until finished, if
        // the torrent uses one.
        let savePath = item["save_path"] as? String ?? ""
        let downloadPath = item["download_path"] as? String ?? ""
        let finished = (item["progress"] as? Double ?? 0) >= 1
        state.savePath = (!finished && !downloadPath.isEmpty) ? downloadPath : savePath
        state.pieces = Data(pieceStates.map { $0 == 2 ? 1 : 0 })
        let ordered = files.sorted { ($0["index"] as? Int ?? 0) < ($1["index"] as? Int ?? 0) }
        state.filePaths = ordered.map { $0["name"] as? String ?? "" }
        state.fileWanted = ordered.map { NSNumber(value: ($0["priority"] as? Int ?? 1) != 0) }
        state.uploaded = int64(item["uploaded"])
        state.downloaded = int64(item["downloaded"])
        state.addedTime = int64(item["added_on"])
        state.completedTime = int64(item["completion_on"])
        state.seedingTime = int64(item["seeding_time"])
        state.activeTime = int64(item["time_active"])
        state.uploadLimit = int64(item["up_limit"])
        state.downloadLimit = int64(item["dl_limit"])
        state.ratioLimit = item["ratio_limit"] as? Double ?? -2
        state.seedingTimeLimit = (item["seeding_time_limit"] as? NSNumber)?.int64Value ?? -2
        let status = item["state"] as? String ?? ""
        state.stopped = status.hasPrefix("stopped") || status.hasPrefix("paused")
        // qBittorrent lost the files or failed on them: its piece states
        // say nothing, and the torrent would download again here.
        let filesMissing = (status == "missingFiles") || (status == "error")

        guard let torrent = try? QBTMigration.torrent(fromQBittorrentMetadata: metadata, remoteState: state) else { return damaged }
        let tags = (item["tags"] as? String ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return MigrationSources.candidate(torrent, existing: existing, stopsUnfinished: false,
                                          category: item["category"] as? String ?? "", tags: tags, stopped: nil,
                                          filesMissing: filesMissing, allowPublic: allowPublic)
    }

    /// A torrent as torrents/info lists it: JSON values, never changed.
    private struct Item: @unchecked Sendable {
        let values: [String: Any]
    }

    private static func int64(_ value: Any?) -> Int64 {
        (value as? NSNumber)?.int64Value ?? 0
    }
}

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

import SwiftUI
import UniformTypeIdentifiers

/// What kind of content a file holds, by its extension.
enum FileKind: Int, CaseIterable, Hashable {
    case video
    case audio
    case subtitles
    case images
    case archives
    case other

    /// Subtitle formats, which have no common Uniform Type.
    private static let subtitleExtensions: Set<String> = ["srt", "ass", "ssa", "sub", "idx", "sup", "vtt", "smi", "lrc"]
    /// Common formats that macOS may not know a Uniform Type for.
    private static let knownExtensions: [String: FileKind] = [
        "mkv": .video, "m2ts": .video, "ts": .video, "rmvb": .video, "webm": .video, "flv": .video, "vob": .video,
        "flac": .audio, "ape": .audio, "dts": .audio, "dsf": .audio, "dff": .audio, "opus": .audio,
        "webp": .images, "avif": .images, "jxl": .images,
        "rar": .archives, "7z": .archives, "iso": .archives,
    ]

    init(fileExtension: String) {
        if fileExtension.isEmpty {
            self = .other
        } else if Self.subtitleExtensions.contains(fileExtension) {
            self = .subtitles
        } else if let known = Self.knownExtensions[fileExtension] {
            self = known
        } else if let type = UTType(filenameExtension: fileExtension) {
            if type.conforms(to: .audiovisualContent) && !type.conforms(to: .audio) {
                self = .video
            } else if type.conforms(to: .audio) {
                self = .audio
            } else if type.conforms(to: .image) {
                self = .images
            } else if type.conforms(to: .archive) || type.conforms(to: .diskImage) {
                self = .archives
            } else {
                self = .other
            }
        } else {
            self = .other
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .video: "Video"
        case .audio: "Audio"
        case .subtitles: "Subtitles"
        case .images: "Images"
        case .archives: "Archives"
        case .other: "Other"
        }
    }

    /// The lowercased extension of a file name, or "" without one.
    static func fileExtension(of name: String) -> String {
        (name as NSString).pathExtension.lowercased()
    }
}

/// Which files a file list shows, by type.
enum FileTypeFilter: Hashable {
    case all
    case kind(FileKind)
    case fileExtension(String)

    func matches(_ fileExtension: String, kind: FileKind) -> Bool {
        switch self {
        case .all: true
        case .kind(let wanted): kind == wanted
        case .fileExtension(let wanted): fileExtension == wanted
        }
    }

    func matches(_ fileExtension: String) -> Bool {
        matches(fileExtension, kind: FileKind(fileExtension: fileExtension))
    }
}

/// How many files of each kind and extension a list has.
struct FileTypeSummary: Equatable {
    struct Group: Equatable {
        let kind: FileKind
        let count: Int
        /// By count, most first.
        let extensions: [(name: String, count: Int)]

        static func == (lhs: Group, rhs: Group) -> Bool {
            lhs.kind == rhs.kind && lhs.count == rhs.count
                && lhs.extensions.elementsEqual(rhs.extensions) { $0.name == $1.name && $0.count == $1.count }
        }
    }

    let total: Int
    let groups: [Group]

    init(fileExtensions: some Sequence<String>) {
        var counts: [String: Int] = [:]
        var total = 0
        for fileExtension in fileExtensions {
            counts[fileExtension, default: 0] += 1
            total += 1
        }
        let byKind = Dictionary(grouping: counts) { FileKind(fileExtension: $0.key) }
        self.total = total
        groups = FileKind.allCases.compactMap { kind in
            guard let members = byKind[kind] else { return nil }
            let extensions = members
                .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                .map { (name: $0.key, count: $0.value) }
            return Group(kind: kind, count: members.reduce(0) { $0 + $1.value }, extensions: extensions)
        }
    }

    static let empty = FileTypeSummary(fileExtensions: [])
}

/// A menu that filters a file list by type, with buttons that download or
/// skip the files it shows.
struct FileTypeFilterBar: View {
    @Binding var filter: FileTypeFilter
    let summary: FileTypeSummary
    let downloadOnlyShown: () -> Void
    let skipShown: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                Button("All Types (\(summary.total))") { filter = .all }
                ForEach(summary.groups, id: \.kind) { group in
                    Section(String(localized: group.kind.title)) {
                        Button("All \(String(localized: group.kind.title)) (\(group.count))") { filter = .kind(group.kind) }
                        ForEach(group.extensions, id: \.name) { item in
                            Button("\(Self.title(ofExtension: item.name)) (\(item.count))") { filter = .fileExtension(item.name) }
                        }
                    }
                }
            } label: {
                Label(title, systemImage: "line.3.horizontal.decrease.circle")
            }
            .fixedSize()
            .help("Show only files of one type")
            if filter != .all {
                Button("Download Only These", action: downloadOnlyShown)
                    .help("Download the files shown and skip all others")
                Button("Skip These", action: skipShown)
                    .help("Do not download the files shown")
            }
        }
        .controlSize(.small)
    }

    private var title: String {
        switch filter {
        case .all: String(localized: "All Types")
        case .kind(let kind): String(localized: kind.title)
        case .fileExtension(let name): Self.title(ofExtension: name)
        }
    }

    static func title(ofExtension name: String) -> String {
        name.isEmpty ? String(localized: "No Extension") : "." + name
    }
}

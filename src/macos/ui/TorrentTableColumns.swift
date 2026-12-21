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

import QuiltbitServices
import SwiftUI

extension TorrentTableView {
    @TableColumnBuilder<TorrentItem, TorrentSort>
    var mainColumns: some TableColumnContent<TorrentItem, TorrentSort> {
        TableColumn(Text(verbatim: "#"), value: \TorrentItem.queueOrder) { (torrent: TorrentItem) in
            NumberText(torrent.queuePosition < 0 ? "" : "\(torrent.queuePosition + 1)")
                .densityRow()
        }
        .width(min: 28, ideal: 36)
        .alignment(.trailing)
        .customizationID("queuePosition")
        // Shown only while the queue is on, unless the user picked otherwise.
        .defaultVisibility(model.isQueueingEnabled ? .automatic : .hidden)

        TableColumn("Name", value: \TorrentItem.name) { (torrent: TorrentItem) in
            NameCell(torrent: torrent)
                .densityRow()
        }
        .width(min: 160, ideal: 320)
        .customizationID("name")

        TableColumn("Size", value: \TorrentItem.size) { (torrent: TorrentItem) in
            NumberText(Format.bytes(torrent.size))
                .foregroundStyle(.secondary)
                .densityRow()
        }
        .width(min: 60, ideal: 80)
        .alignment(.trailing)
        .customizationID("size")

        TableColumn("Progress", value: \TorrentItem.progress) { (torrent: TorrentItem) in
            ProgressCell(torrent: torrent)
                .densityRow()
        }
        .width(min: 80, ideal: 130)
        .customizationID("progress")

        TableColumn("Status", value: \TorrentItem.statusText) { (torrent: TorrentItem) in
            StatusCell(torrent: torrent)
                .densityRow()
        }
        .width(min: 70, ideal: 100)
        .customizationID("status")
        .defaultVisibility(.hidden)
    }

    @TableColumnBuilder<TorrentItem, TorrentSort>
    var transferColumns: some TableColumnContent<TorrentItem, TorrentSort> {
        TableColumn("Seeds", value: \TorrentItem.seeds) { (torrent: TorrentItem) in
            NumberText("\(torrent.seeds) (\(torrent.totalSeeds))")
                .densityRow()
        }
        .width(min: 50, ideal: 70)
        .alignment(.trailing)
        .customizationID("seeds")

        TableColumn("Peers", value: \TorrentItem.leechers) { (torrent: TorrentItem) in
            NumberText("\(torrent.leechers) (\(torrent.totalLeechers))")
                .densityRow()
        }
        .width(min: 50, ideal: 70)
        .alignment(.trailing)
        .customizationID("peers")

        // Keeps the ID of the former Down Speed column, and so its width and place.
        TableColumn("Speed", value: \TorrentItem.speed) { (torrent: TorrentItem) in
            SpeedCell(torrent: torrent)
                .densityRow()
        }
        .width(min: 70, ideal: 180)
        .alignment(.trailing)
        .customizationID("downloadSpeed")

        TableColumn("ETA", value: \TorrentItem.eta) { (torrent: TorrentItem) in
            NumberText(torrent.etaText)
                .densityRow()
        }
        .width(min: 50, ideal: 70)
        .alignment(.trailing)
        .customizationID("eta")

        TableColumn("Ratio", value: \TorrentItem.ratio) { (torrent: TorrentItem) in
            NumberText(Format.ratio(torrent.ratio))
                .densityRow()
        }
        .width(min: 44, ideal: 56)
        .alignment(.trailing)
        .customizationID("ratio")
    }

    @TableColumnBuilder<TorrentItem, TorrentSort>
    var detailColumns: some TableColumnContent<TorrentItem, TorrentSort> {
        TableColumn("Category", value: \TorrentItem.category) { (torrent: TorrentItem) in
            Text(torrent.category)
                .foregroundStyle(.secondary)
                .densityRow()
        }
        .width(min: 60, ideal: 100)
        .customizationID("category")

        TableColumn("Tags", value: \TorrentItem.tagsText) { (torrent: TorrentItem) in
            Text(torrent.tagsText)
                .lineLimit(1)
                .foregroundStyle(.secondary)
                .help(torrent.tagsText)
                .densityRow()
        }
        .width(min: 60, ideal: 100)
        .customizationID("tags")

        TableColumn("Added On", value: \TorrentItem.addedOn) { (torrent: TorrentItem) in
            DateCell(date: torrent.addedOn)
                .densityRow()
        }
        .width(min: 60, ideal: 90)
        .customizationID("addedOn")

        TableColumn("Tracker", value: \TorrentItem.trackerHost) { (torrent: TorrentItem) in
            Text(torrent.trackerHost)
                .lineLimit(1)
                .foregroundStyle(.secondary)
                .densityRow()
        }
        .width(min: 80, ideal: 140)
        .customizationID("tracker")
        .defaultVisibility(.hidden)

        TableColumn("Downloaded", value: \TorrentItem.downloaded) { (torrent: TorrentItem) in
            NumberText(Format.bytes(torrent.downloaded))
                .foregroundStyle(.secondary)
                .densityRow()
        }
        .width(min: 60, ideal: 80)
        .alignment(.trailing)
        .customizationID("downloaded")
        .defaultVisibility(.hidden)

        TableColumn("Uploaded", value: \TorrentItem.uploaded) { (torrent: TorrentItem) in
            NumberText(Format.bytes(torrent.uploaded))
                .foregroundStyle(.secondary)
                .densityRow()
        }
        .width(min: 60, ideal: 80)
        .alignment(.trailing)
        .customizationID("uploaded")
        .defaultVisibility(.hidden)

        TableColumn("Save Path", value: \TorrentItem.savePath) { (torrent: TorrentItem) in
            Text(torrent.savePath)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)
                .densityRow()
        }
        .width(min: 80, ideal: 200)
        .customizationID("savePath")
        .defaultVisibility(.hidden)
    }
}

/// Short, as Finder's lists show dates; the whole date in the help tag.
private struct DateCell: View {
    let date: Date

    var body: some View {
        // Read so that "Today" and "Yesterday" move on at midnight.
        _ = DayClock.shared.day
        return Text(verbatim: Format.shortDate(date))
            .foregroundStyle(.secondary)
            .help(date.formatted(date: .complete, time: .shortened))
    }
}

/// Changes when the calendar day does, for the views that name days.
@MainActor
@Observable
private final class DayClock {
    static let shared = DayClock()

    private(set) var day = Date.now

    @ObservationIgnored private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { DayClock.shared.day = .now }
        }
    }
}

private struct NumberText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(verbatim: text).monospacedDigit()
    }
}

/// Download and upload side by side, each in a part of its own wide enough
/// for any speed, so that each lines up from row to row.
private struct SpeedCell: View {
    let torrent: TorrentItem

    var body: some View {
        if torrent.state == .moving {
            // The move's speed, with no arrow: it is neither.
            NumberText(Format.speed(torrent.moveProgress?.speed ?? 0))
        } else {
            HStack(spacing: 8) {
                SpeedPart(arrow: "↓", speed: torrent.downloadSpeed)
                SpeedPart(arrow: "↑", speed: torrent.uploadSpeed)
            }
        }
    }
}

private struct SpeedPart: View {
    let arrow: String
    let speed: Int64

    var body: some View {
        ZStack(alignment: .trailing) {
            NumberText("\(arrow) \(Format.speed(888_800_000))").hidden()
            NumberText(speed > 0 ? "\(arrow) \(Format.speed(speed))" : "")
        }
    }
}

private struct NameCell: View {
    let torrent: TorrentItem
    @Environment(\.isQueueReorderable) private var isQueueReorderable

    var body: some View {
        let text = Text(torrent.name)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(torrent.name)
        // A queued row is dragged whole then, to reorder the queue.
        if isQueueReorderable && torrent.queuePosition >= 0 {
            text
        } else {
            text.draggable(torrent.id)
        }
    }
}

extension TorrentItem {
    fileprivate var hasTrackerProblem: Bool {
        hasTrackerError || hasAnnounceError
    }

    /// What is wrong, and what to do about it; empty when nothing is.
    fileprivate var problemHelp: String {
        if isWaitingForDrive {
            return String(localized: "Connect the drive again, and the torrent starts by itself.")
        }
        if isWaitingForSpace {
            return String(localized: "Its drive is low on space. Free up space, and the torrent starts by itself.")
        }
        if !errorMessage.isEmpty { return errorMessage }
        guard hasTrackerProblem else { return "" }
        let summary = hasTrackerError
            ? String(localized: "Tracker error")
            : String(localized: "Tracker unreachable")
        return trackerMessage.isEmpty ? summary : "\(summary): \(trackerMessage)"
    }
}

private struct StatusCell: View {
    let torrent: TorrentItem

    private var hasTrackerProblem: Bool { torrent.hasTrackerProblem }

    private var help: String { torrent.problemHelp }

    var body: some View {
        HStack(spacing: 4) {
            if torrent.isWaitingForDrive {
                Image(systemName: "externaldrive.badge.xmark")
                    .foregroundStyle(.secondary)
            } else if torrent.isWaitingForSpace {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .foregroundStyle(Color.yellow)
            } else if torrent.isErrored {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(Color.red)
            } else if hasTrackerProblem {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(torrent.hasTrackerError ? Color.red : Color.yellow)
            }
            Text(torrent.statusText)
                .foregroundStyle(torrent.isWaitingForDrive ? Color.secondary : torrent.isErrored ? Color.red : Color.primary)
        }
        .help(help)
    }
}

/// A number only, colored by state: the first matching case wins.
private struct ProgressCell: View {
    let torrent: TorrentItem

    @Environment(\.backgroundProminence) private var backgroundProminence

    var body: some View {
        // Selected rows sit on the accent color: no colored text there.
        NumberText(torrent.progressText)
            .foregroundStyle(backgroundProminence == .increased ? .white : torrent.progressColor)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .help(torrent.progressHelp)
    }
}

/// The progress number, as the progress column and the details bar show it.
extension TorrentItem {
    /// While moving, the move's progress rather than the download's.
    private var shownProgress: Double {
        guard state == .moving else { return progress }
        return moveProgress?.fraction ?? 0
    }

    /// The running move's, once measured.
    fileprivate var moveProgress: MoveProgress? {
        guard state == .moving, case .moving(let progress?) = move else { return nil }
        return progress
    }

    /// While moving, the time the move has left.
    fileprivate var etaText: String {
        if state == .moving {
            guard let progress = moveProgress, progress.speed > 0 else { return "" }
            return Format.eta(progress.eta)
        }
        return isCompleted || isStopped ? "" : Format.eta(eta)
    }

    var progressText: String {
        shownProgress >= 1 ? 1.0.formatted(.percent) : Format.percent(shownProgress)
    }

    /// The state, by the number's color alone (DESIGN.md, "Progress column").
    var progressColor: Color {
        if isErrored || hasTrackerError { return .red }
        if isChecking || state == .moving { return .primary }
        // Before downloading and seeding: those also count stopped and
        // queued states.
        switch state {
        case .stoppedDownloading, .stoppedUploading, .queuedDownloading, .queuedUploading:
            return .secondary
        default:
            break
        }
        if isDownloading { return .accentText }
        if isUploading { return .completedText }
        return .secondary
    }

    var progressHelp: String {
        let problem = problemHelp
        return problem.isEmpty ? statusText : "\(statusText)\n\(problem)"
    }
}

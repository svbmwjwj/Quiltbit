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

import QBTBridge
import QuiltbitServices
import SwiftUI

/// Transfer statistics as the client counts them: the session's totals,
/// as the Qt UI's statistics dialog, the torrents' totals by tracker, with
/// those of removed torrents, and what each tracker moved day by day.
struct StatisticsPage: View {
    @Environment(SessionModel.self) private var model
    /// As the background core recorded it; read again every minute.
    @State private var history: TrackerHistorySnapshot?
    @State private var sortOrder = [KeyPathComparator(\TrackerStatistics.uploaded, order: .reverse)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 40) {
                totals("All Time", rows: allTimeRows)
                totals("This Session", rows: sessionRows)
            }
            .padding(Metrics.margin)
            Divider()
            TrackerTrendChart(history: history)
                .padding(Metrics.margin)
            Divider()
            trackerTable
            Divider()
            Text("Client-side statistics. Trackers count what is announced to them and apply their own rules, such as freeleech and double upload, so their numbers differ. All-time totals count what moved in Quiltbit; the table also counts what torrents brought from another client, and includes torrents removed since recording began.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, Metrics.paneInset)
        }
        // Fill the window, as the bar at the bottom did.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .navigationTitle("Statistics")
        .modifier(EmptyToolbar())
        .task {
            while !Task.isCancelled {
                history = TrackerHistorySnapshot.decode(QBTServiceHub.trackerHistory)
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    // MARK: Totals

    private var allTimeRows: [(LocalizedStringKey, String)] {
        let status = model.transferStatus
        let downloaded = status?.allTimeDownload ?? 0
        let uploaded = status?.allTimeUpload ?? 0
        return [
            ("Downloaded", Format.bytes(downloaded)),
            ("Uploaded", Format.bytes(uploaded)),
            // As the Qt UI: a ratio only once both directions moved.
            ("Share ratio", downloaded > 0 && uploaded > 0 ? Format.ratio(Double(uploaded) / Double(downloaded)) : "–"),
        ]
    }

    private var sessionRows: [(LocalizedStringKey, String)] {
        let status = model.transferStatus
        return [
            ("Downloaded", Format.bytes(status?.sessionDownload ?? 0)),
            ("Uploaded", Format.bytes(status?.sessionUpload ?? 0)),
            ("Wasted", Format.bytes(status?.sessionWasted ?? 0)),
            ("Connected peers", (status?.connectedPeers ?? 0).formatted()),
        ]
    }

    private func totals(_ title: LocalizedStringKey, rows: [(LocalizedStringKey, String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                ForEach(rows.indices, id: \.self) { index in
                    GridRow {
                        Text(rows[index].0)
                            .foregroundStyle(.secondary)
                        Text(rows[index].1)
                            .monospacedDigit()
                            .textSelection(.enabled)
                            .gridColumnAlignment(.trailing)
                    }
                }
            }
        }
    }

    // MARK: By tracker

    private var trackerRows: [TrackerStatistics] {
        TrackerStatistics.grouped(model.torrents, removed: history?.removed ?? [:]).sorted(using: sortOrder)
    }

    private var trackerTable: some View {
        Table(trackerRows, sortOrder: $sortOrder) {
            TableColumn("Tracker", value: \.host) { row in
                Text(row.host.isEmpty ? String(localized: "No tracker") : row.host)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(row.host.isEmpty ? .secondary : .primary)
                    .densityRow()
            }
            .width(min: 160, ideal: 240)
            TableColumn("Torrents", value: \.torrentCount) { row in
                Text(row.torrentCount.formatted()).monospacedDigit()
            }
            .width(min: 56, ideal: 70)
            TableColumn("Removed", value: \.removedCount) { row in
                Text(row.removedCount.formatted()).monospacedDigit()
            }
            .width(min: 56, ideal: 70)
            TableColumn("Size", value: \.size) { row in
                Text(Format.bytes(row.size)).monospacedDigit()
            }
            .width(min: 70, ideal: 90)
            TableColumn("Uploaded", value: \.uploaded) { row in
                Text(Format.bytes(row.uploaded)).monospacedDigit()
            }
            .width(min: 70, ideal: 90)
            TableColumn("Downloaded", value: \.downloaded) { row in
                Text(Format.bytes(row.downloaded)).monospacedDigit()
            }
            .width(min: 70, ideal: 90)
            TableColumn("Ratio", value: \.ratio) { row in
                Text(row.uploaded == 0 && row.downloaded == 0 ? "–" : Format.ratio(row.ratio)).monospacedDigit()
            }
            .width(min: 50, ideal: 60)
        }
        .overlay {
            if trackerRows.isEmpty {
                ContentUnavailableView("No Torrents", systemImage: "chart.bar")
            }
        }
    }
}

/// A toolbar with nothing to show, so that the window keeps the transfers
/// page's toolbar height on this page, which has no buttons of its own.
private struct EmptyToolbar: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.toolbar {
                ToolbarSpacer(.flexible)
            }
        } else {
            content
        }
    }
}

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

import Charts
import QuiltbitServices
import SwiftUI

/// What each tracker's torrents uploaded or downloaded each day of the last
/// 30, as the background core recorded it.
struct TrackerTrendChart: View {
    let history: TrackerHistorySnapshot?
    @AppStorage("Statistics/TrendDirection") private var direction = Direction.uploaded

    private enum Direction: String {
        case uploaded, downloaded
    }

    private struct Point: Identifiable {
        let day: Date
        let tracker: String
        let bytes: Double

        var id: String { "\(day.timeIntervalSinceReferenceDate) \(tracker)" }
    }

    private static let dayCount = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Last 30 Days").font(.headline)
                Spacer()
                Picker("Direction", selection: $direction) {
                    Text("Uploaded").tag(Direction.uploaded)
                    Text("Downloaded").tag(Direction.downloaded)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            chart
            if let since = history?.since {
                Text("Recorded since \(since.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var chart: some View {
        let range = dayRange
        let points = points(in: range, direction: direction)
        return Chart(points) { point in
            BarMark(
                x: .value("Day", point.day, unit: .day),
                y: .value("Bytes", point.bytes)
            )
            .foregroundStyle(by: .value("Tracker", point.tracker))
        }
        .chartXScale(domain: range.lowerBound...range.upperBound)
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let bytes = value.as(Double.self) {
                        Text(Format.bytes(Int64(bytes)))
                    }
                }
            }
        }
        .frame(height: 180)
        .overlay {
            if points.isEmpty {
                Text(emptyText(in: range))
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Says whether these days have traffic only the other way, so that an
    /// empty chart doesn't read as nothing recorded at all.
    private func emptyText(in range: Range<Date>) -> String {
        let other: Direction = direction == .uploaded ? .downloaded : .uploaded
        guard !points(in: range, direction: other).isEmpty else {
            return String(localized: "Nothing recorded in these days")
        }
        return direction == .uploaded
            ? String(localized: "Nothing uploaded in these days")
            : String(localized: "Nothing downloaded in these days")
    }

    /// From the start of the first day shown to the end of today.
    private var dayRange: Range<Date> {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let first = calendar.date(byAdding: .day, value: 1 - Self.dayCount, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        return first..<end
    }

    private func points(in range: Range<Date>, direction: Direction) -> [Point] {
        guard let days = history?.days else { return [] }
        let calendar = Calendar.current
        let noTracker = String(localized: "No tracker")
        var result: [Point] = []
        var day = range.lowerBound
        while day < range.upperBound {
            for (host, totals) in days[TrackerHistorySnapshot.dayKey(day)] ?? [:] {
                let bytes = direction == .uploaded ? totals.uploaded : totals.downloaded
                if bytes > 0 {
                    result.append(Point(day: day, tracker: host.isEmpty ? noTracker : host, bytes: Double(bytes)))
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        // A stable order, so that each tracker keeps its place in the stacks.
        return result.sorted { $0.tracker < $1.tracker }
    }
}

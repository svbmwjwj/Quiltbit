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
import SwiftUI

/// Seeding limits and the queue: the Qt UI's BitTorrent options that
/// private trackers' users change.
struct SeedingPane: View {
    @Environment(SessionModel.self) private var model
    @State private var revision = 0

    private static let privateFooter: LocalizedStringKey = "Check your private trackers' seeding rules before you set limits; stopping too early can count against your account."

    var body: some View {
        let _ = revision
        let privateRatio = setting($revision, get: { QBTSettings.ratioLimit }, set: { QBTSettings.ratioLimit = $0 })
        let privateSeedingTime = setting($revision, get: { QBTSettings.seedingTimeLimit }, set: { QBTSettings.seedingTimeLimit = $0 })
        let privateInactiveTime = setting($revision, get: { QBTSettings.inactiveSeedingTimeLimit }, set: { QBTSettings.inactiveSeedingTimeLimit = $0 })
        let publicRatio = setting($revision, get: { QBTSettings.publicRatioLimit }, set: { QBTSettings.publicRatioLimit = $0 })
        let publicSeedingTime = setting($revision, get: { QBTSettings.publicSeedingTimeLimit }, set: { QBTSettings.publicSeedingTimeLimit = $0 })
        let publicInactiveTime = setting($revision, get: { QBTSettings.publicInactiveSeedingTimeLimit }, set: { QBTSettings.publicInactiveSeedingTimeLimit = $0 })

        Form {
            if model.isBTMode {
                SeedingLimitsSection(
                    header: "Private torrents",
                    footer: Self.privateFooter,
                    ratio: privateRatio,
                    seedingTime: privateSeedingTime,
                    inactiveTime: privateInactiveTime,
                    showsSharedControls: false,
                    revision: $revision
                )
                SeedingLimitsSection(
                    header: "Public torrents",
                    footer: nil,
                    ratio: publicRatio,
                    seedingTime: publicSeedingTime,
                    inactiveTime: publicInactiveTime,
                    showsSharedControls: false,
                    revision: $revision
                )
                if hasAnyLimit(privateRatio, privateSeedingTime, privateInactiveTime)
                    || hasAnyLimit(publicRatio, publicSeedingTime, publicInactiveTime) {
                    Section {
                        SharedShareLimitControls(revision: $revision)
                    } footer: {
                        Text("Applies to both private and public torrents.")
                    }
                }
            } else {
                SeedingLimitsSection(
                    header: "Seeding limits",
                    footer: Self.privateFooter,
                    ratio: privateRatio,
                    seedingTime: privateSeedingTime,
                    inactiveTime: privateInactiveTime,
                    showsSharedControls: true,
                    revision: $revision
                )
            }
            queueSection
        }
    }

    private func hasAnyLimit(_ ratio: Binding<Double>, _ seedingTime: Binding<Int32>, _ inactiveTime: Binding<Int32>) -> Bool {
        ratio.wrappedValue >= 0 || seedingTime.wrappedValue >= 0 || inactiveTime.wrappedValue >= 0
    }

    private var queueSection: some View {
        Section {
            Toggle("Queue torrents", isOn: setting($revision, get: { QBTSettings.queueingEnabled }, set: { QBTSettings.queueingEnabled = $0 }))
            if QBTSettings.queueingEnabled {
                LimitField(title: "Active downloads", value: count(setting($revision, get: { QBTSettings.maxActiveDownloads }, set: { QBTSettings.maxActiveDownloads = $0 })))
                LimitField(title: "Active uploads", value: count(setting($revision, get: { QBTSettings.maxActiveUploads }, set: { QBTSettings.maxActiveUploads = $0 })))
                LimitField(title: "Active torrents", value: count(setting($revision, get: { QBTSettings.maxActiveTorrents }, set: { QBTSettings.maxActiveTorrents = $0 })))
            }
        } header: {
            Text("Queue")
        }
    }

    private func count(_ binding: Binding<Int32>) -> Binding<Int> {
        Binding { max(0, Int(binding.wrappedValue)) } set: { binding.wrappedValue = Int32(clamping: $0 > 0 ? $0 : -1) }
    }
}

private struct SeedingLimitsSection: View {
    let header: LocalizedStringKey
    let footer: LocalizedStringKey?
    let ratio: Binding<Double>
    let seedingTime: Binding<Int32>
    let inactiveTime: Binding<Int32>
    let showsSharedControls: Bool
    @Binding var revision: Int

    var body: some View {
        Section {
            Toggle("When ratio reaches", isOn: enabled(ratio, off: -1, on: 1))
            if ratio.wrappedValue >= 0 {
                TextField("Ratio", value: ratio, format: .number.precision(.fractionLength(0...2)))
            }
            Toggle("When seeding time reaches", isOn: enabled(seedingTime, off: -1, on: 1440))
            if seedingTime.wrappedValue >= 0 {
                minutesField(seedingTime)
            }
            Toggle("When inactive seeding time reaches", isOn: enabled(inactiveTime, off: -1, on: 1440))
            if inactiveTime.wrappedValue >= 0 {
                minutesField(inactiveTime)
            }
            if showsSharedControls, ratio.wrappedValue >= 0 || seedingTime.wrappedValue >= 0 || inactiveTime.wrappedValue >= 0 {
                SharedShareLimitControls(revision: $revision)
            }
        } header: {
            Text(header)
        } footer: {
            if let footer {
                Text(footer)
            }
        }
    }

    private func minutesField(_ binding: Binding<Int32>) -> some View {
        LabeledContent("Minutes") {
            TextField("Minutes", value: Binding { Int(binding.wrappedValue) } set: { binding.wrappedValue = Int32(clamping: max(0, $0)) }, format: .number.grouping(.never))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
        }
    }

    private func enabled<Value: Comparable & Numeric>(_ binding: Binding<Value>, off: Value, on: Value) -> Binding<Bool> {
        Binding { binding.wrappedValue >= 0 } set: { binding.wrappedValue = $0 ? on : off }
    }
}

private struct SharedShareLimitControls: View {
    @Binding var revision: Int

    var body: some View {
        if QBTCoreFeatures.shareLimitsMode {
            Picker("Limits apply when", selection: setting($revision, get: { QBTBitTorrentSettings.shareLimitsMode }, set: { QBTBitTorrentSettings.shareLimitsMode = $0 })) {
                Text("Any limit is reached").tag(Int32(0))
                Text("All limits are reached").tag(Int32(1))
            }
        }
        Picker("Then", selection: setting($revision, get: { QBTSettings.shareLimitAction }, set: { QBTSettings.shareLimitAction = $0 })) {
            Text("Stop torrent").tag(Int32(0))
            Text("Remove torrent").tag(Int32(1))
            Text("Remove torrent and its files").tag(Int32(3))
            Text("Enable super seeding").tag(Int32(2))
        }
    }
}

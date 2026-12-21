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

/// The floating bar under the torrent table, laid out as Music's player
/// bar: what is selected at the leading end, and at the trailing end one
/// button that starts or stops it, the details, the files, the connection's
/// status and the alternative speed limits. As in Music, a button that can
/// act is bright and one that cannot is dim. The total speeds are not
/// shown: the table shows each torrent's.
struct DetailsBar: View {
    @Binding var tab: TorrentDetails.Tab
    /// Whether the card shows a page.
    let isOpen: Bool

    @Environment(SessionModel.self) private var model
    @AppStorage(DetailsBarLayout.storageKey) private var layout = DetailsBarLayout()
    @State private var isCustomizing = false

    /// Icons in the proportions of Music's player bar, measured in pixels
    /// on its 48.5 pt bar: play drawn 14 x 16.5 pt, the trailing icons 11
    /// to 16 pt high with their centers 33.5 pt apart, ending 14 pt from the
    /// bar's ends. Drawn sizes, not alignment rects, which are about a third
    /// smaller: at 16 pt the trailing icons draw 16 to 18 pt high, with 120
    /// to 163 pt² of ink. Start and Stop, filled, sit among them with as
    /// much ink: Start draws 14.75 x 15 (134 pt²), Stop 11 x 11.75 (128 pt²).
    static let startIconSize = 18.0
    static let stopIconSize = 14.0
    static let iconSize = 16.0
    /// A trailing icon's frame; with no spacing, centers 34 pt apart.
    static let iconFrame = 34.0
    /// A space, by default between Start or Stop and the pages: wider than
    /// between two icons, since one acts on the torrents and the others
    /// show them. As wide as a separator with its padding.
    static let spaceWidth = 13.0
    /// The summary's text starts where the capsule's rounded end meets its
    /// straight edge, half the bar's height from the leading end (32 pt);
    /// nearer, it looked crowded against the curve. The last icon ends
    /// 16.5 pt from the trailing end, near Music's 14 pt on its 48.5 pt
    /// bar. The text starts 1 pt inside its frame; the tortoise, last by
    /// default, 6.75 pt inside its 40 pt frame.
    static var leadingInset: Double { Metrics.floatingBarHeight / 2 - 1 }
    static let trailingInset = 10.0

    var body: some View {
        let selected = model.torrents(model.selection)
        HStack(spacing: 12) {
            summary(selected)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                ForEach(Array(layout.items.enumerated()), id: \.offset) { _, item in
                    if !item.needsQueueing || model.isQueueingEnabled {
                        view(for: item, selected: selected)
                    }
                }
            }
            // Music's icons have heavy strokes; the regular weight looks thin.
            .font(.system(size: Self.iconSize, weight: .semibold))
            .fixedSize()
        }
        .padding(.leading, Self.leadingInset)
        .padding(.trailing, Self.trailingInset)
        .frame(height: Metrics.floatingBarHeight)
        .contentShape(Capsule())
        .contextMenu {
            Button("Customize Control Bar…") { isCustomizing = true }
        }
        .sheet(isPresented: $isCustomizing) {
            DetailsBarCustomization(layout: $layout)
        }
    }

    @ViewBuilder
    private func view(for item: DetailsBarItem, selected: [TorrentItem]) -> some View {
        let hasSelection = !selected.isEmpty
        switch item {
        case .startStop:
            startStopButton(selected)
        case .details:
            pageButton(item.title, "info.circle", isShown: isOpen && tab != .files, isEnabled: selected.count == 1) {
                // The details page last shown, General at first.
                if tab == .files { tab = .general }
            }
        case .files:
            pageButton(item.title, TorrentDetails.Tab.files.systemImage,
                       isShown: isOpen && tab == .files, isEnabled: selected.count == 1) {
                tab = .files
            }
        case .connection:
            connection
                .frame(width: Self.iconFrame, height: Self.iconFrame)
        case .alternativeSpeed:
            alternativeSpeedButton
        case .recheck:
            actionButton(item, help: "Check the selected torrents' downloaded data", isEnabled: hasSelection) {
                model.recheck(model.selection)
            }
        case .reannounce:
            actionButton(item, help: "Announce the selected torrents to their trackers now", isEnabled: hasSelection) {
                model.reannounce(model.selection)
            }
        case .reveal:
            actionButton(item, help: "Show the selected torrents' files in Finder", isEnabled: hasSelection) {
                model.revealInFinder(model.selection)
            }
        case .remove:
            actionButton(item, help: "Remove the selected torrents", isEnabled: hasSelection) {
                model.requestRemoval(model.torrents(model.selection))
            }
        case .moveToTop:
            queueButton(item, .top, isEnabled: hasSelection)
        case .moveUp:
            queueButton(item, .up, isEnabled: hasSelection)
        case .moveDown:
            queueButton(item, .down, isEnabled: hasSelection)
        case .moveToBottom:
            queueButton(item, .bottom, isEnabled: hasSelection)
        case .settings:
            actionButton(item, help: "Open the settings", isEnabled: true) {
                AppDelegate.shared.showSettings()
            }
        case .space:
            Self.space
        case .separator:
            Self.separator
        }
    }

    static var space: some View {
        Color.clear.frame(width: spaceWidth, height: iconFrame)
    }

    static var separator: some View {
        Divider()
            .frame(height: 18)
            .padding(.horizontal, 6)
    }

    private func actionButton(_ item: DetailsBarItem, help: LocalizedStringKey, isEnabled: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(item.title, systemImage: item.systemImage ?? "")
                .labelStyle(.iconOnly)
                .foregroundStyle(Self.style(isEnabled: isEnabled))
                .frame(width: Self.iconFrame, height: Self.iconFrame)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(help)
        .disabled(!isEnabled)
    }

    private func queueButton(_ item: DetailsBarItem, _ move: SessionModel.QueueMove, isEnabled: Bool) -> some View {
        actionButton(item, help: "Move the selected torrents in the download queue", isEnabled: isEnabled) {
            model.moveInQueue(model.selection, move)
        }
    }

    @ViewBuilder
    private func summary(_ selected: [TorrentItem]) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if !model.isRestored {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Loading torrents…")
                }
                .foregroundStyle(.secondary)
            } else if selected.count == 1, let torrent = selected.first {
                Text(torrent.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(torrent.name)
                Text(torrent.progressText)
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(torrent.progressColor)
                    .help(torrent.progressHelp)
            } else if selected.isEmpty {
                Text("\(model.torrents.count) torrents")
                    .foregroundStyle(.secondary)
            } else {
                Text("\(selected.count) torrents selected")
                Text("\(Format.bytes(selected.reduce(0) { $0 + $1.size })) in total")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    /// Opens the card on its page, chosen by `choose`, or closes the card
    /// when its page is already shown.
    private func pageButton(_ title: String, _ systemImage: String, isShown: Bool, isEnabled: Bool,
                            choose: @escaping () -> Void) -> some View {
        Button {
            if isShown {
                model.isDetailsShown = false
            } else {
                choose()
                HangLog.note("details tab: \(tab.rawValue)")
                model.isDetailsShown = true
            }
        } label: {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .foregroundStyle(Self.style(isEnabled: isEnabled))
                .frame(width: Self.iconFrame, height: Self.iconFrame)
                .background(isShown ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.borderless)
        .help(title)
        .disabled(!isEnabled)
    }

    /// One button for the two states, as Music's play and pause: Stop while
    /// any selected torrent runs, which stops them all, Start once all are
    /// stopped, dim while nothing is selected.
    @ViewBuilder
    private func startStopButton(_ selected: [TorrentItem]) -> some View {
        let isEnabled = !selected.isEmpty
        if isEnabled && !selected.allSatisfy(\.isStopped) {
            transportButton("Stop", "stop.fill", size: Self.stopIconSize, help: "Stop the selected torrents",
                            isEnabled: isEnabled) {
                model.stop(model.selection)
            }
        } else {
            transportButton("Start", "play.fill", size: Self.startIconSize, help: "Start the selected torrents",
                            isEnabled: isEnabled) {
                model.start(model.selection)
            }
        }
    }

    private func transportButton(_ title: LocalizedStringKey, _ systemImage: String, size: Double,
                                 help: LocalizedStringKey, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(Self.style(isEnabled: isEnabled))
                .frame(width: Self.iconFrame, height: Self.iconFrame)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(help)
        .disabled(!isEnabled)
    }

    /// Bright when the button can act, dim when it cannot, as Music's.
    /// Black (white in dark mode) as Music's, measured #000000 on its
    /// player bar: `Color.primary`, not the `.primary` style, which a
    /// borderless button draws gray while its window is inactive.
    private static func style(isEnabled: Bool) -> AnyShapeStyle {
        isEnabled ? AnyShapeStyle(Color.primary) : AnyShapeStyle(.tertiary)
    }

    /// The globe while peers can connect, the slashed globe while they
    /// cannot; white as the other icons, the tooltip says which.
    @ViewBuilder
    private var connection: some View {
        if model.hasIncomingConnections {
            Image(systemName: "network")
                .foregroundStyle(.primary)
                .help("Other peers can connect to you.")
                .accessibilityLabel("Connected")
        } else {
            Image(systemName: "network.slash")
                .foregroundStyle(.primary)
                .help("No incoming connections yet. Check the listening port and your firewall.")
                .accessibilityLabel("Firewalled")
        }
    }

    private var alternativeSpeedButton: some View {
        Button {
            model.toggleAlternativeSpeedLimits()
        } label: {
            Label("Alternative Speed Limits", systemImage: model.isAlternativeSpeedEnabled ? "tortoise.fill" : "tortoise")
                .labelStyle(.iconOnly)
                .foregroundStyle(model.isAlternativeSpeedEnabled ? Color.accentColor : Color.primary)
                .frame(width: Self.iconFrame + 6, height: Self.iconFrame)
                // On, on a light capsule, as Music's shuffle when it is on.
                .background(model.isAlternativeSpeedEnabled ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                            in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(alternativeSpeedHelp)
    }

    private var alternativeSpeedHelp: String {
        let limit = { (bytes: Int32) in bytes > 0 ? Format.bytes(Int64(bytes)) + "/s" : String(localized: "unlimited") }
        let down = limit(QBTSpeedLimits.alternativeDownloadLimit)
        let up = limit(QBTSpeedLimits.alternativeUploadLimit)
        return model.isAlternativeSpeedEnabled
            ? String(localized: "Alternative speed limits are on: ↓ \(down), ↑ \(up). Click to turn them off.")
            : String(localized: "Click to switch to the alternative speed limits: ↓ \(down), ↑ \(up).")
    }
}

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
import SwiftUI

/// The torrent table with the details floating over its bottom edge, as the
/// player bar of Apple Music: a bar with the selection's actions and summary,
/// the details pages and the connection's status, which opens a page into a
/// card above it. The rows scroll under both, and the table keeps the
/// selected row clear of the card when it opens.
struct TransfersPane: View {
    var body: some View {
        GeometryReader { geometry in
            TorrentTableView()
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    FloatingDetails(paneSize: geometry.size)
                }
        }
    }
}

/// The details bar, and the card of the selected page while one torrent is
/// selected and the details are shown. The card is resized by dragging its
/// top edge, or expanded to fill the transfer list; both are remembered.
private struct FloatingDetails: View {
    private static let minCardHeight = 120.0
    /// What the table keeps of its height under an open card: its header and
    /// a few rows.
    private static let minTableHeight = 120.0
    /// The area along the card's top edge that can be dragged.
    private static let handleHeight = 8.0
    /// The bar's capsule, and the card's corners, all alike.
    private static let cornerRadius = Metrics.floatingBarHeight / 2

    let paneSize: CGSize

    @Environment(SessionModel.self) private var model
    @AppStorage("Details/Height") private var storedHeight = 260.0
    @AppStorage("Inspector/Tab") private var tab = TorrentDetails.Tab.general
    /// Whether the card fills the transfer list, above the bar.
    @AppStorage("Details/Expanded") private var isExpanded = false
    /// The height while the edge is dragged; stored when the drag ends.
    @State private var draggedHeight: Double?
    @State private var dragStartHeight: Double?

    var body: some View {
        let maxHeight = max(Self.minCardHeight,
                            paneSize.height - Metrics.floatingBarHeight - Metrics.paneInset
                                - Metrics.floatingBarBottomInset - Self.minTableHeight)
        let width = min(paneSize.width - 2 * Metrics.paneInset,
                        max(Metrics.floatingBarMinWidth, paneSize.width * Metrics.floatingBarWidthShare))
        let fullHeight = max(Self.minCardHeight,
                             paneSize.height - Metrics.floatingBarHeight - Metrics.paneInset - Metrics.floatingBarBottomInset)
        let torrent = model.isDetailsShown ? model.inspectedTorrent : nil
        VStack(spacing: 0) {
            if let torrent {
                TorrentDetails(torrent: torrent, tab: $tab, isExpanded: $isExpanded)
                    // The lists sit on the card's glass, as those of Music's
                    // sidebar.
                    .scrollContentBackground(.hidden)
                    // Or a table still fills its rows with the list color,
                    // near black on the glass in dark mode.
                    .alternatingRowBackgrounds(.disabled)
                    .frame(height: isExpanded ? fullHeight : clamped(draggedHeight ?? storedHeight, maxHeight: maxHeight))
                    .overlay(alignment: .top) {
                        if !isExpanded { handle(maxHeight: maxHeight) }
                    }
                Divider()
            }
            DetailsBar(tab: $tab, isOpen: torrent != nil)
        }
        .modifier(FloatingBackground(cornerRadius: Self.cornerRadius))
        .frame(width: max(0, width))
        .padding(.top, Metrics.paneInset)
        .padding(.bottom, Metrics.floatingBarBottomInset)
        .frame(maxWidth: .infinity)
    }

    private func handle(maxHeight: Double) -> some View {
        Color.clear
            .frame(height: Self.handleHeight)
            .contentShape(Rectangle())
            .onHover { isInside in
                if isInside {
                    NSCursor.resizeUpDown.push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = dragStartHeight ?? clamped(storedHeight, maxHeight: maxHeight)
                        dragStartHeight = start
                        draggedHeight = clamped(start - drag.translation.height, maxHeight: maxHeight)
                    }
                    .onEnded { _ in
                        if let draggedHeight { storedHeight = draggedHeight }
                        draggedHeight = nil
                        dragStartHeight = nil
                    }
            )
    }

    private func clamped(_ height: Double, maxHeight: Double) -> Double {
        min(max(height, Self.minCardHeight), maxHeight)
    }
}

/// The same glass for the bar and for the card above it, so that the bar
/// keeps its tone when a page opens.
private struct FloatingBackground: ViewModifier {
    let cornerRadius: Double

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            // The regular glass, as Music's player bar: the rows show through
            // it faintly (black text behind Music's bar measures #CD), and
            // no shadow is added to the glass's own (1 px under Music's).
            content
                .clipShape(shape)
                .glassEffect(.regular, in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .clipShape(shape)
                .overlay(shape.strokeBorder(.separator))
                .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        }
    }
}

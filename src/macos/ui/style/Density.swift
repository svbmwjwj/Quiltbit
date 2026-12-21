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

/// How much room the app's lists give each row: the system's three sidebar
/// sizes ("Sidebar icon size" in System Settings), so that a table row is as
/// tall as a sidebar row. Only the spacing changes; the text stays the
/// system's body size.
enum Density: CaseIterable {
    case compact
    case standard
    case comfortable

    /// The density of the "Sidebar icon size" setting in System Settings.
    @MainActor
    static var system: Density {
        let table = NSTableView()
        table.style = .sourceList
        table.rowSizeStyle = .default
        switch table.rowHeight {
        case ..<28: return .compact
        case ..<36: return .standard
        default: return .comfortable
        }
    }

    /// The height of a list or table row with one line of text.
    var rowHeight: CGFloat {
        switch self {
        case .compact: 24
        case .standard: 32
        case .comfortable: 40
        }
    }

    /// The least height of a table cell's content: a row adds 8 points
    /// above and below its cells.
    var rowContentHeight: CGFloat { rowHeight - 8 }

    /// Above and below a list row with two or more lines of text.
    var multilineRowPadding: CGFloat {
        switch self {
        case .compact: 0
        case .standard: 4
        case .comfortable: 8
        }
    }
}

extension EnvironmentValues {
    @Entry var density = Density.standard
}

private struct DensityRoot: ViewModifier {
    @State private var density = Density.system

    func body(content: Content) -> some View {
        content
            .environment(\.density, density)
            // The system setting may have changed while the app was in the
            // background.
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                density = .system
            }
    }
}

private struct DensityRow: ViewModifier {
    @Environment(\.density) private var density

    func body(content: Content) -> some View {
        content.frame(minHeight: density.rowContentHeight)
    }
}

private struct DensityMultilineRow: ViewModifier {
    @Environment(\.density) private var density

    func body(content: Content) -> some View {
        content.padding(.vertical, density.multilineRowPadding)
    }
}

extension View {
    /// Gives the window's lists the system's density: for the root view of
    /// each window.
    func densityRoot() -> some View {
        modifier(DensityRoot())
    }

    /// Sets the height of a table row: for a cell of a column that is
    /// always shown, or every cell when the user can hide columns.
    func densityRow() -> some View {
        modifier(DensityRow())
    }

    /// Spaces out a list row with two or more lines of text.
    func densityMultilineRow() -> some View {
        modifier(DensityMultilineRow())
    }
}

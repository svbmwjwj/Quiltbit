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

/// A settings pane made of `SettingsRow`s, two sections side by side, and
/// `SettingsWideRow`s, sections across the whole width. Each row starts
/// below the taller side of the row above, so that the sections side by
/// side line up at the top. A pane taller than the window scrolls.
struct SettingsColumns<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                content
            }
            .padding(.vertical, -SettingsRow<EmptyView, EmptyView>.verticalOverlap)
        }
    }
}

/// One row of a `SettingsColumns` pane: sections on the left and on the
/// right, each side a grouped form, aligned at the top.
struct SettingsRow<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    /// Each form keeps a margin on every side. Between the columns, the two
    /// make one margin, as wide as the window's edges; between the rows,
    /// one gap, as between sections in a form.
    fileprivate static var horizontalOverlap: CGFloat { -10 }
    fileprivate static var verticalOverlap: CGFloat { -10 }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Form { leading }
                .contentMargins(.trailing, Self.horizontalOverlap, for: .scrollContent)
            Form { trailing }
                .contentMargins(.leading, Self.horizontalOverlap, for: .scrollContent)
        }
        .contentMargins(.vertical, Self.verticalOverlap, for: .scrollContent)
        .scrollDisabled(true)
    }
}

/// One row of a `SettingsColumns` pane across its whole width: a grouped
/// form, as in a pane of one column.
struct SettingsWideRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Form { content }
            .contentMargins(.vertical, SettingsRow<EmptyView, EmptyView>.verticalOverlap, for: .scrollContent)
            .scrollDisabled(true)
    }
}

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

/// The filter menu's toolbar icon: filled while a filter hides torrents, as
/// Music's, and with a red dot while a tracker answered a torrent with an
/// error. SF Symbols has no filter symbol with a badge, and the toolbar
/// draws its items' images rather than their views, so the dot is drawn
/// into the image.
struct FilterMenuIcon: View {
    let isFiltering: Bool
    let hasTrackerErrors: Bool

    private var symbolName: String {
        isFiltering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease"
    }

    var body: some View {
        if hasTrackerErrors {
            Image(nsImage: Self.image(symbolName))
        } else {
            Image(systemName: symbolName)
        }
    }

    private static let dotDiameter: CGFloat = 6

    /// The symbol in the label color, which the drawing handler resolves for
    /// the appearance it draws in, with the dot cut into its top trailing
    /// corner.
    private static func image(_ symbolName: String) -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        guard let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return NSImage() }
        let image = NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
            NSColor.labelColor.set()
            rect.fill(using: .sourceAtop)
            let dot = NSRect(x: rect.maxX - dotDiameter, y: rect.maxY - dotDiameter, width: dotDiameter, height: dotDiameter)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.systemRed.set()
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
        image.accessibilityDescription = String(localized: "Tracker Error")
        return image
    }
}

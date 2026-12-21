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

/// The app's colors beyond the system's, from the warm gradient of the app
/// icon. The accent color is the asset catalog's AccentColor, named in
/// Info.plist; the other status colors are the system's (red for errors,
/// yellow for warnings).
extension Color {
    /// Uploads, beside downloads in the accent color.
    static let upload = Color("UploadColor")
    /// Completed torrents, a muted green that sits with the warm accent.
    static let completed = Color("CompletedColor")
    /// Text in the accent color: one step darker in light mode, and fixed to
    /// the brand orange whatever accent System Settings chooses.
    static let accentText = Color("AccentTextColor")
    /// Text in the completed color: one step darker in light mode.
    static let completedText = Color("CompletedTextColor")
}

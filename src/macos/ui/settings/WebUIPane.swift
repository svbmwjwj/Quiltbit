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

/// The Extensions pane's fields: the Web UI, kept to what browser
/// extensions on this Mac need. Extensions sign in with the API key, so
/// there is no username or password to set. The fields take effect
/// together when the switch changes or the port is done with, since the
/// Web UI restarts when they change. The settings this pane doesn't show
/// keep their values.
struct WebUIForm: Equatable {
    /// Only this Mac can connect.
    static let address = "127.0.0.1"

    var isEnabled = QBTSettings.webUIEnabled
    var port = Int(QBTSettings.webUIPort)

    func apply() {
        QBTSettings.webUIEnabled = isEnabled
        QBTSettings.webUIAddress = Self.address
        QBTSettings.webUIPort = Int32(clamping: port)
        QBTSettings.webUIPortForwardingEnabled = false
        QBTSettings.webUIBypassWhitelistAuth = false
        if isEnabled {
            // The Web UI doesn't start without a password. No one types
            // this one: the API key is the way in.
            if !QBTSettings.hasWebUIPassword {
                QBTSettings.setWebUIPassword(UUID().uuidString + UUID().uuidString)
            }
            if QBTWebUISettings.apiKey.isEmpty {
                QBTWebUISettings.generateAPIKey()
            }
        }
        QBTSettings.applyWebUI()
    }
}

struct WebUIPane: View {
    @State private var form = WebUIForm()
    // What was last applied, so that a port left unchanged doesn't restart
    // the Web UI.
    @State private var appliedForm = WebUIForm()
    @FocusState private var isPortFocused: Bool
    // Draws the API key again once turning the interface on made one.
    @State private var keyRevision = 0

    var body: some View {
        Form {
            Section {
                Toggle("Enable the browser extension interface", isOn: $form.isEnabled)
            } footer: {
                Text("Lets browser extensions on this Mac add and control torrents, through the Web API. Only this Mac can connect.")
            }
            Section {
                TextField("Port", value: $form.port, format: .number.grouping(.never))
                    .focused($isPortFocused)
            } footer: {
                Text(verbatim: "http://\(WebUIForm.address):\(form.port)")
                    .textSelection(.enabled)
            }
            WebUIAPIKeySection()
                .id(keyRevision)
        }
        .onSubmit(apply)
        // The port takes effect when it is left, like a switch when it flips.
        .onChange(of: isPortFocused) { apply() }
        .onChange(of: form.isEnabled) { apply() }
        .onDisappear(perform: apply)
    }

    private func apply() {
        guard form != appliedForm else { return }
        form.apply()
        appliedForm = form
        keyRevision += 1
    }
}

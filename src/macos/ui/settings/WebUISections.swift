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
import QBTBridge
import SwiftUI

struct WebUIAPIKeySection: View {
    private enum Change {
        case generate, rotate, delete
    }

    @State private var maskedKey = QBTWebUISettings.maskedAPIKey
    @State private var change: Change?

    var body: some View {
        Section {
            LabeledContent("Current key") {
                HStack {
                    Text(maskedKey.isEmpty ? String(localized: "None") : maskedKey)
                        .font(.body.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(QBTWebUISettings.apiKey, forType: .string)
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .help("Copy the API key")
                    .disabled(maskedKey.isEmpty)
                    Button(maskedKey.isEmpty ? "Generate…" : "Rotate…") {
                        change = maskedKey.isEmpty ? .generate : .rotate
                    }
                    Button("Delete…") { change = .delete }
                        .disabled(maskedKey.isEmpty)
                }
            }
        } header: {
            Text("API key")
        } footer: {
            Text("In PT-depiler, leave the username empty and enter this key as the password. Changes to the key take effect at once.")
        }
        .alert(title(of: change), isPresented: Binding { change != nil } set: { if !$0 { change = nil } }, presenting: change) { change in
            switch change {
            case .generate:
                Button("Generate") { perform(change) }
            case .rotate:
                Button("Rotate") { perform(change) }
            case .delete:
                Button("Delete", role: .destructive) { perform(change) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { change in
            switch change {
            case .generate:
                Text("Apps can use the key to control Quiltbit through the Web API.")
            case .rotate:
                Text("The current key stops working at once, and a new key is generated.")
            case .delete:
                Text("The current key stops working at once.")
            }
        }
    }

    private func title(of change: Change?) -> String {
        switch change {
        case .generate: String(localized: "Generate an API key?")
        case .rotate: String(localized: "Rotate the API key?")
        case .delete: String(localized: "Delete the API key?")
        case nil: ""
        }
    }

    private func perform(_ change: Change) {
        switch change {
        case .generate, .rotate:
            QBTWebUISettings.generateAPIKey()
        case .delete:
            QBTWebUISettings.deleteAPIKey()
        }
        maskedKey = QBTWebUISettings.maskedAPIKey
    }
}

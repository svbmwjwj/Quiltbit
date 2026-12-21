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

/// A pane of the settings window.
enum SettingsPane: String, CaseIterable {
    case general, notifications, downloads, network, seeding, webUI, backup

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .notifications: String(localized: "Notifications")
        case .downloads: String(localized: "Downloads")
        case .network: String(localized: "Network")
        case .seeding: String(localized: "Seeding")
        case .webUI: String(localized: "Extensions")
        case .backup: String(localized: "Migration")
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .notifications: "bell"
        case .downloads: "arrow.down.circle"
        case .network: "network"
        case .seeding: "arrow.up.circle"
        case .webUI: "puzzlepiece.extension"
        case .backup: "arrow.triangle.2.circlepath"
        }
    }

    @MainActor @ViewBuilder
    var content: some View {
        switch self {
        case .general: GeneralPane()
        case .notifications: NotificationsPane()
        case .downloads: DownloadsPane()
        case .network: NetworkPane()
        case .seeding: SeedingPane()
        case .webUI: WebUIPane()
        case .backup: BackupPane()
        }
    }
}

/// The settings window's content: the panes as tabs in the toolbar, as in
/// Safari's settings. The window takes each pane's height. Changes apply at
/// once, except in the Extensions pane, which has its own Apply
/// button.
final class SettingsTabViewController: NSTabViewController {
    private static let paneKey = "Settings/Pane"
    private static let width: CGFloat = 620

    init(model: SessionModel) {
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        for pane in SettingsPane.allCases {
            let root = pane.content
                .formStyle(.grouped)
                .frame(width: Self.width)
                .frame(maxHeight: Self.maxHeight)
                .environment(model)
            let host = NSHostingController(rootView: root)
            host.sizingOptions = .preferredContentSize
            host.title = pane.title
            let item = NSTabViewItem(viewController: host)
            item.identifier = pane.rawValue
            item.label = pane.title
            item.image = NSImage(systemSymbolName: pane.systemImage, accessibilityDescription: pane.title)
            addTabViewItem(item)
        }
        // A pane that is gone, such as RSS, opens General.
        let stored = SettingsPane(rawValue: UserDefaults.standard.string(forKey: Self.paneKey) ?? "") ?? .general
        selectedTabViewItemIndex = SettingsPane.allCases.firstIndex(of: stored) ?? 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        if let pane = tabViewItem?.identifier as? String {
            UserDefaults.standard.set(pane, forKey: Self.paneKey)
        }
    }

    /// Taller panes scroll, so that the window fits on the screen.
    private static var maxHeight: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 800
        return max(400, screen - 120)
    }
}

/// Reads and writes one core setting. The core is the only copy of the
/// value; `revision` makes the pane draw again after a write.
@MainActor
func setting<Value>(_ revision: Binding<Int>, get: @escaping () -> Value, set: @escaping (Value) -> Void) -> Binding<Value> {
    Binding {
        _ = revision.wrappedValue
        return get()
    } set: { value in
        set(value)
        revision.wrappedValue += 1
    }
}

/// A speed limit in KiB/s, as the Qt UI shows it, for a value in bytes/s.
@MainActor
func kibibytes(_ binding: Binding<Int32>) -> Binding<Int> {
    Binding {
        Int(binding.wrappedValue / 1024)
    } set: {
        binding.wrappedValue = Int32(clamping: max(0, $0) * 1024)
    }
}

/// A folder path with a button to choose it.
struct FolderField: View {
    let title: LocalizedStringKey
    @Binding var path: String

    var body: some View {
        LabeledContent(title) {
            HStack {
                Text(path.isEmpty ? String(localized: "None") : path)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                    .help(path)
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = false
                    panel.canChooseDirectories = true
                    panel.canCreateDirectories = true
                    if !path.isEmpty { panel.directoryURL = URL(fileURLWithPath: path) }
                    if panel.runModal() == .OK, let url = panel.url {
                        path = url.path
                    }
                }
            }
        }
    }
}

/// A whole number, where 0 means "no limit" and shows as such.
struct LimitField: View {
    let title: LocalizedStringKey
    @Binding var value: Int
    var unit: LocalizedStringKey?

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, value: $value, format: .number.grouping(.never), prompt: Text("Unlimited"))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 90)
                if let unit {
                    Text(unit).foregroundStyle(.secondary)
                }
            }
        }
    }
}

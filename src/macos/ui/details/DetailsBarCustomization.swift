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

/// Customize Control Bar, from the control bar's context menu: the details bar's
/// buttons arranged by dragging, as the system's Customize Toolbar sheet
/// arranges the toolbar's. The bar at the top is edited in place: items are
/// dragged into it from the palette, moved within it, and dragged out of it
/// to remove them; Restore Defaults puts back the default set. The summary
/// at its leading end stays.
struct DetailsBarCustomization: View {
    @Binding var layout: DetailsBarLayout

    @Environment(\.dismiss) private var dismiss
    /// The bar's item under a drag, highlighted.
    @State private var targetIndex: Int?
    @State private var isBarTargeted = false

    private static let paletteCellWidth = 84.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            bar
            Text("Drag your favorite items into the control bar…")
                .padding(.top, 8)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.paletteCellWidth), spacing: 4, alignment: .top)],
                      alignment: .leading, spacing: 12) {
                ForEach(DetailsBarItem.allCases) { item in
                    paletteCell(item)
                        .draggable(Payload.item(item).rawValue) {
                            paletteCell(item)
                        }
                }
            }
            HStack {
                Button("Restore Defaults") { layout = DetailsBarLayout() }
                    .disabled(layout == DetailsBarLayout())
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 8)
        }
        .padding(20)
        .frame(width: 640)
        // Dropped anywhere off the bar, an item of the bar is removed.
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { payloads, _ in
            guard case .bar(let index) = payloads.first.flatMap(Payload.init(rawValue:)),
                  layout.items.indices.contains(index) else { return false }
            layout.items.remove(at: index)
            return true
        }
    }

    /// The bar as it will look, in place of its glass a material capsule.
    private var bar: some View {
        capsule(items: layout.items, isEditable: true)
            .overlay(Capsule().strokeBorder(Color.accentColor, lineWidth: 2).opacity(isBarTargeted ? 1 : 0))
            // Dropped on the summary or after the last item, an item is
            // added at the end.
            .dropDestination(for: String.self) { payloads, _ in
                drop(payloads, at: layout.items.count)
            } isTargeted: { isBarTargeted = $0 }
    }

    private func capsule(items: [DetailsBarItem], isEditable: Bool) -> some View {
        HStack(spacing: 12) {
            Text("Torrent name and progress")
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    if isEditable {
                        barCell(item)
                            .background(targetIndex == index ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                                        in: RoundedRectangle(cornerRadius: 6))
                            .draggable(Payload.bar(index).rawValue) {
                                barCell(item)
                            }
                            // Dropped on an item's leading half, before it;
                            // on its trailing half, after it.
                            .dropDestination(for: String.self) { payloads, location in
                                drop(payloads, at: location.x < Self.width(of: item) / 2 ? index : index + 1)
                            } isTargeted: { isTargeted in
                                if isTargeted {
                                    targetIndex = index
                                } else if targetIndex == index {
                                    targetIndex = nil
                                }
                            }
                    } else {
                        barCell(item)
                    }
                }
            }
            .font(.system(size: DetailsBar.iconSize, weight: .semibold))
            .fixedSize()
        }
        .padding(.leading, DetailsBar.leadingInset)
        .padding(.trailing, DetailsBar.trailingInset)
        .frame(height: Metrics.floatingBarHeight)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.separator))
    }

    /// An item as the bar draws it, bright, with a space outlined so that
    /// it can be seen and dragged.
    @ViewBuilder
    private func barCell(_ item: DetailsBarItem) -> some View {
        switch item {
        case .space:
            RoundedRectangle(cornerRadius: 3)
                .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                .frame(width: DetailsBar.spaceWidth, height: 22)
                .frame(height: DetailsBar.iconFrame)
        case .separator:
            DetailsBar.separator
                .frame(height: DetailsBar.iconFrame)
        case .startStop:
            Image(systemName: "play.fill")
                .font(.system(size: DetailsBar.startIconSize, weight: .semibold))
                .frame(width: Self.width(of: item), height: DetailsBar.iconFrame)
        default:
            Image(systemName: item.systemImage ?? "")
                .frame(width: Self.width(of: item), height: DetailsBar.iconFrame)
        }
    }

    private static func width(of item: DetailsBarItem) -> Double {
        switch item {
        case .space, .separator: DetailsBar.spaceWidth
        // The tortoise is wider than the other icons.
        case .alternativeSpeed: DetailsBar.iconFrame + 6
        default: DetailsBar.iconFrame
        }
    }

    private func paletteCell(_ item: DetailsBarItem) -> some View {
        VStack(spacing: 4) {
            Group {
                if let systemImage = item.systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: DetailsBar.iconSize, weight: .semibold))
                } else if item == .space {
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        .frame(width: 22, height: 22)
                } else {
                    // In an HStack, so that the divider stands upright.
                    HStack { Divider() }.frame(height: 22)
                }
            }
            .frame(width: DetailsBar.iconFrame, height: DetailsBar.iconFrame)
            Text(item.title)
                .font(.caption)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: Self.paletteCellWidth)
        .contentShape(Rectangle())
    }

    /// Puts what was dropped at `index` of the bar.
    private func drop(_ payloads: [String], at index: Int) -> Bool {
        targetIndex = nil
        switch payloads.first.flatMap(Payload.init(rawValue:)) {
        case .item(let item):
            layout.insert(item, at: index)
        case .bar(let source):
            layout.move(from: source, to: index)
        case nil:
            return false
        }
        return true
    }

    /// What is dragged, as text: an item from the palette, or an item of
    /// the bar by its place.
    private enum Payload: RawRepresentable {
        case item(DetailsBarItem)
        case bar(Int)

        private static let prefix = "quiltbit.details-bar."

        init?(rawValue: String) {
            guard rawValue.hasPrefix(Self.prefix) else { return nil }
            let value = rawValue.dropFirst(Self.prefix.count)
            if value.hasPrefix("bar:"), let index = Int(value.dropFirst(4)) {
                self = .bar(index)
            } else if value.hasPrefix("item:"), let item = DetailsBarItem(rawValue: String(value.dropFirst(5))) {
                self = .item(item)
            } else {
                return nil
            }
        }

        var rawValue: String {
            switch self {
            case .item(let item): Self.prefix + "item:" + item.rawValue
            case .bar(let index): Self.prefix + "bar:\(index)"
            }
        }
    }
}

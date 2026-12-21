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

import Foundation
import IOKit

/// What a volume is stored on, from the fastest to the most fragile. The
/// disk settings follow the slowest kind in use.
public enum StorageKind: Int, Comparable, Sendable {
    case solidState, rotational, network

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A mounted volume that holds torrent files.
public struct VolumeInfo: Equatable, Sendable {
    public let url: URL
    /// Stays the same when the volume is mounted again, even at another path.
    public let uuid: String?
    /// As Finder shows it.
    public let name: String
    public let isInternal: Bool
    public let kind: StorageKind
    /// Whether the kind was read from the drive, rather than guessed.
    public let isKindKnown: Bool
}

public enum Volumes {
    /// The volume that holds `path`, or nil when that volume is not mounted.
    public static func info(forPath path: String) -> VolumeInfo? {
        guard !path.isEmpty, var url = existingAncestor(of: URL(fileURLWithPath: path)) else { return nil }
        url.removeAllCachedResourceValues()
        guard let values = try? url.resourceValues(forKeys: [.volumeURLKey, .volumeIsLocalKey, .volumeIsInternalKey, .volumeUUIDStringKey, .volumeLocalizedNameKey]),
              let volume = values.volume
        else { return nil }
        let isInternal = values.volumeIsInternal ?? false
        let name = values.volumeLocalizedName ?? volume.lastPathComponent
        if values.volumeIsLocal == false {
            return VolumeInfo(url: volume, uuid: values.volumeUUIDString, name: name, isInternal: false, kind: .network, isKindKnown: true)
        }
        let isSolidState = mediumIsSolidState(volume)
        // Drives behind USB bridges often don't say. Inside a Mac it's an
        // SSD; outside, assume the slower hard drive.
        let kind: StorageKind = (isSolidState ?? isInternal) ? .solidState : .rotational
        return VolumeInfo(url: volume, uuid: values.volumeUUIDString, name: name, isInternal: isInternal, kind: kind, isKindKnown: isSolidState != nil)
    }

    /// The space free for `path` on its volume, counting what macOS can
    /// purge, as Finder shows it; nil when the volume is not mounted.
    public static func freeSpace(forPath path: String) -> (volume: URL, name: String, bytes: Int64)? {
        guard !path.isEmpty, var url = existingAncestor(of: URL(fileURLWithPath: path)) else { return nil }
        url.removeAllCachedResourceValues()
        guard let values = try? url.resourceValues(forKeys: [.volumeURLKey, .volumeLocalizedNameKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]),
              let volume = values.volume,
              // Network volumes may only give the plain figure, and some
              // volumes (disk images, Time Machine, Recovery) give 0 for
              // important usage whatever they hold; both mean unknown.
              let bytes = values.volumeAvailableCapacityForImportantUsage.flatMap({ $0 > 0 ? $0 : nil })
                  ?? values.volumeAvailableCapacity.map(Int64.init)
        else { return nil }
        return (volume.standardizedFileURL, values.volumeLocalizedName ?? volume.lastPathComponent, bytes)
    }

    /// The deepest folder of `url` that exists. Nil for a path under
    /// /Volumes whose volume is not mounted, which would otherwise resolve
    /// to the startup disk.
    private static func existingAncestor(of url: URL) -> URL? {
        let components = url.standardizedFileURL.pathComponents
        if components.count >= 3, components[1] == "Volumes",
           !FileManager.default.fileExists(atPath: "/Volumes/\(components[2])") {
            return nil
        }
        var current = url.standardizedFileURL
        while !FileManager.default.fileExists(atPath: current.path) {
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { return nil }
            current = parent
        }
        return current
    }

    /// The drive's own "Medium Type", found by walking up from the volume's
    /// BSD device; nil when the drive does not report one.
    private static func mediumIsSolidState(_ volume: URL) -> Bool? {
        var fs = statfs()
        guard statfs(volume.path, &fs) == 0 else { return nil }
        let device = withUnsafeBytes(of: &fs.f_mntfromname) { bytes in
            String(cString: bytes.bindMemory(to: CChar.self).baseAddress!)
        }
        guard device.hasPrefix("/dev/") else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, String(device.dropFirst(5))))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let characteristics = IORegistryEntrySearchCFProperty(service, kIOServicePlane, "Device Characteristics" as CFString, kCFAllocatorDefault, IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
        switch (characteristics as? [String: Any])?["Medium Type"] as? String {
        case "Solid State": return true
        case "Rotational": return false
        default: return nil
        }
    }
}

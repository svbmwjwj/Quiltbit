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
import QBTBridge

/// The torrent list the background services work on: a copy of the core's,
/// taken when it changes, at most four times a second. The services look at
/// each copy first, then the listeners, such as the app's SessionModel, hear
/// about it. Runs wherever the core does, with or without a user interface.
///
/// In an app connected to a background core (QBTRemote.isActive) the
/// services run there; this then copies their state along with the list.
@MainActor
public final class CoreTorrents {
    public static let shared = CoreTorrents()

    public private(set) var torrents: [QBTTorrent] = []
    public private(set) var isRestored = false
    /// Set once the core starts shutting down: from then on nothing may
    /// call into it, as its session is freed while AppKit's run loop still
    /// serves the timers and blocks queued before.
    public private(set) var isShutDown = false
    /// The background core's services, as of the last refresh; empty unless
    /// connected to one.
    public private(set) var remoteState = QBTServiceState()
    private(set) var remoteWaitingForDrive = Set<String>()
    private(set) var remoteWaitingForSpace = Set<String>()

    private let session = QBTSession.shared
    private var isRefreshScheduled = false
    private var isFetching = false
    private var isRefetchNeeded = false
    private var listeners: [() -> Void] = []

    private init() {
        subscribe()
    }

    private func subscribe() {
        if QBTRemote.isActive {
            // The core's own services listen to the session there.
            QBTServiceHub.onChange = { [weak self] in
                self?.scheduleRefresh()
            }
        } else {
            session.onChange = { [weak self] in
                self?.scheduleRefresh()
            }
            // Quitting the app calls shutDown() before; a signal and the Web
            // UI's shutdown only reach the core.
            session.onShutDown = { [weak self] in
                self?.shutDown()
            }
        }
    }

    /// After connecting to a new background core, which knows none of this
    /// app's listeners.
    public func reconnected() {
        subscribe()
        refresh()
    }

    /// Called after each refresh, once the services have seen the new list.
    public func addListener(_ listener: @escaping () -> Void) {
        listeners.append(listener)
    }

    /// Stops copying the core's list, before the core shuts down.
    public func shutDown() {
        isShutDown = true
    }

    private func scheduleRefresh() {
        guard !isRefreshScheduled, !isShutDown else { return }
        isRefreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.isRefreshScheduled = false
            self?.refresh()
        }
    }

    /// Copies the core's list now; a background core's as soon as it
    /// answers, so that the main thread never waits for it to build the list.
    public func refresh() {
        guard !isShutDown else { return }
        guard QBTRemote.isActive else {
            update(torrents: session.torrents)
            return
        }
        // One request at a time: a refresh asked for meanwhile follows it.
        guard !isFetching else {
            isRefetchNeeded = true
            return
        }
        isFetching = true
        QBTRemote.fetchTorrents { [weak self] torrents in
            MainActor.assumeIsolated {
                self?.fetched(torrents)
            }
        }
    }

    private func fetched(_ torrents: [QBTTorrent]?) {
        isFetching = false
        if let torrents {
            update(torrents: torrents)
        }
        if isRefetchNeeded {
            isRefetchNeeded = false
            refresh()
        }
    }

    private func update(torrents: [QBTTorrent]) {
        isRestored = session.isRestored
        self.torrents = torrents
        if QBTRemote.isActive {
            remoteState = QBTServiceHub.state
            remoteWaitingForDrive = Set(remoteState.waitingForDrive)
            remoteWaitingForSpace = Set(remoteState.waitingForSpace)
        } else {
            DriveMonitor.shared.update(torrents: torrents)
            MoveMonitor.shared.update(torrents: torrents)
        }
        StorageTuning.shared.update(torrentSavePaths: torrents.map(\.savePath))
        for listener in listeners {
            listener()
        }
    }

    public func start(_ ids: Set<String>) {
        session.startTorrents(Array(ids))
    }

    public func stop(_ ids: Set<String>) {
        session.stopTorrents(Array(ids))
    }
}

public extension QBTTorrentState {
    var isStopped: Bool { self == .stoppedDownloading || self == .stoppedUploading }
    var isErrored: Bool { self == .error || self == .missingFiles }

    /// As `TorrentImpl::isDownloading()`.
    var isDownloading: Bool {
        switch self {
        case .downloading, .downloadingMetadata, .forcedDownloadingMetadata, .stalledDownloading,
             .checkingDownloading, .stoppedDownloading, .queuedDownloading, .forcedDownloading:
            true
        default:
            false
        }
    }

    /// As `TorrentImpl::isUploading()`.
    var isUploading: Bool {
        switch self {
        case .uploading, .stalledUploading, .checkingUploading, .queuedUploading, .forcedUploading: true
        default: false
        }
    }
}

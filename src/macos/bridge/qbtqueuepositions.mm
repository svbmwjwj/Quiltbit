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

#include "qbtqueuepositions.h"

#include <chrono>

#include <libtorrent/torrent_handle.hpp>

#include "base/bittorrent/session.h"
#include "base/bittorrent/torrentimpl.h"

namespace
{
    // Until then, the queue may have changed since the torrents' last status
    // update.
    std::chrono::steady_clock::time_point g_reorderedUntil;
}

void QueuePositions::noteReordered()
{
    // The core asks libtorrent for the torrents' status once per refresh
    // interval; the next answer after this one has the new positions.
    const std::chrono::milliseconds interval {BitTorrent::Session::instance()->refreshInterval()};
    g_reorderedUntil = std::chrono::steady_clock::now() + (2 * interval) + std::chrono::seconds(1);
}

int QueuePositions::of(const BitTorrent::Torrent *torrent)
{
    // From the last status update, which comes up to a refresh interval
    // after a reordering: right after one, libtorrent itself is asked. A
    // reordering never takes a torrent into or out of the queue.
    const int position = torrent->queuePosition();
    if ((position < 0) || (std::chrono::steady_clock::now() >= g_reorderedUntil))
        return position;
    try
    {
        const auto *impl = static_cast<const BitTorrent::TorrentImpl *>(torrent);
        return static_cast<int>(impl->nativeHandle().queue_position());
    }
    catch (const std::exception &)
    {
        return position;
    }
}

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

// Quiltbit supports PT mode (private torrents only) and BT mode
// (also accepts public torrents and magnet links). Not for Swift.

#pragma once

#include <functional>

class QObject;

namespace BitTorrent
{
    class Torrent;
}

namespace PrivateOnly
{
    enum class TorrentMode : int
    {
        PT = 0,
        BT = 1
    };

    TorrentMode mode();
    bool isBTMode();
    // Persists mode, updates live Session DHT/PeX/LSD/anonymous/add-trackers
    // settings, and stops all public torrents when switching to PT mode.
    void setMode(TorrentMode mode);
    // Whether the current mode differs from the mode at startup (PeX requires a restart).
    bool isPexRestartRequired();

    // Whether a torrent is private with metadata (i.e. allowed in PT mode).
    // The inverse (!isAllowed) defines a "public" torrent.
    bool isAllowed(const BitTorrent::Torrent *torrent);

    // Public seeding limits stored in SettingsStorage (-1 = off / unlimited).
    double publicRatioLimit();
    void setPublicRatioLimit(double limit);
    int publicSeedingTimeLimit();
    void setPublicSeedingTimeLimit(int minutes);
    int publicInactiveSeedingTimeLimit();
    void setPublicInactiveSeedingTimeLimit(int minutes);

    // Stops all public torrents in the session.
    void stopPublicTorrents();

    // Installs session hooks in the core:
    // - Both modes: turns off again the settings the mode keeps off (anonymous
    //   mode; in PT mode also DHT, PeX, LSD and added trackers) when the Web
    //   API turns them on.
    // - PT mode: stops restored/loaded public torrents, guards torrentStarted
    //   against starting public torrents, removes newly added public torrents
    //   (calling onRemoved before removal).
    // - BT mode: applies public seeding limits to newly added public torrents,
    //   warns via Log::WARNING when a magnet receives metadata and turns out
    //   private (and reverts auto-applied public limits back to global).
    void install(QObject *context, std::function<void (const BitTorrent::Torrent *torrent)> onRemoved);
}

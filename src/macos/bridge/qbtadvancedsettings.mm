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

#import "qbtadvancedsettings.h"

#include "base/bittorrent/session.h"
#include "base/bittorrent/torrentcontentremoveoption.h"
#include "base/preferences.h"
#include "bridgeutils.h"
#include "settingsmacros.h"

using namespace BridgeUtils;

namespace
{
    BitTorrent::Session *session()
    {
        return BitTorrent::Session::instance();
    }

    Preferences *preferences()
    {
        return Preferences::instance();
    }
}

@implementation QBTAdvancedSettings

+ (BOOL)usesLibtorrent2
{
#ifdef QBT_USES_LIBTORRENT2
    return YES;
#else
    return NO;
#endif
}

// qBittorrent section

QBT_ENUM(torrentContentRemoveOption, setTorrentContentRemoveOption, session(), torrentContentRemoveOption, setTorrentContentRemoveOption, BitTorrent::TorrentContentRemoveOption)
QBT_BOOL(confirmTorrentRecheck, setConfirmTorrentRecheck, preferences(), confirmTorrentRecheck, setConfirmTorrentRecheck)
QBT_BOOL(recheckTorrentsOnCompletion, setRecheckTorrentsOnCompletion, preferences(), recheckTorrentsOnCompletion, recheckTorrentsOnCompletion)
QBT_INT(refreshInterval, setRefreshInterval, session(), refreshInterval, setRefreshInterval)
QBT_INT(saveResumeDataInterval, setSaveResumeDataInterval, session(), saveResumeDataInterval, setSaveResumeDataInterval)
QBT_BOOL(confirmRemoveAllTags, setConfirmRemoveAllTags, preferences(), confirmRemoveAllTags, setConfirmRemoveAllTags)
QBT_BOOL(reannounceWhenAddressChanged, setReannounceWhenAddressChanged, session(), isReannounceWhenAddressChangedEnabled, setReannounceWhenAddressChangedEnabled)

// libtorrent section

QBT_INT(asyncIOThreads, setAsyncIOThreads, session(), asyncIOThreads, setAsyncIOThreads)
QBT_INT(hashingThreads, setHashingThreads, session(), hashingThreads, setHashingThreads)
QBT_ENUM(diskIOType, setDiskIOType, session(), diskIOType, setDiskIOType, BitTorrent::DiskIOType)
QBT_ENUM(diskIOReadMode, setDiskIOReadMode, session(), diskIOReadMode, setDiskIOReadMode, BitTorrent::DiskIOReadMode)
QBT_ENUM(diskIOWriteMode, setDiskIOWriteMode, session(), diskIOWriteMode, setDiskIOWriteMode, BitTorrent::DiskIOWriteMode)

@end

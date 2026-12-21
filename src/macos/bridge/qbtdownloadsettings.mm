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

#import "qbtdownloadsettings.h"

#include "base/bittorrent/session.h"
#include "base/bittorrent/torrentcontentlayout.h"
#include "base/global.h"
#include "base/settingsstorage.h"
#include "base/torrentfileswatcher.h"
#include "bridgeutils.h"
#include "settingsmacros.h"

using namespace BridgeUtils;

namespace
{
    const QString MinimumFreeSpaceKey = u"Quiltbit/Storage/MinimumFreeSpace"_s;
    const QString TorrentsStoppedForSpaceKey = u"Quiltbit/Storage/TorrentsStoppedForSpace"_s;
    // Room for macOS updates, swap and local snapshots on a small startup disk.
    const qint64 DefaultMinimumFreeSpace = 20'000'000'000;

    BitTorrent::Session *session()
    {
        return BitTorrent::Session::instance();
    }
}

@implementation QBTDownloadSettings

QBT_ENUM(contentLayout, setContentLayout, session(), torrentContentLayout, setTorrentContentLayout, BitTorrent::TorrentContentLayout)
QBT_BOOL(addToQueueTop, setAddToQueueTop, session(), isAddTorrentToQueueTop, setAddTorrentToQueueTop)
QBT_ENUM(stopCondition, setStopCondition, session(), torrentStopCondition, setTorrentStopCondition, BitTorrent::Torrent::StopCondition)

+ (void)removeWatchedFolders
{
    const auto removeAll = []
    {
        auto *watcher = TorrentFilesWatcher::instance();
        for (const Path &path : asConst(watcher->folders().keys()))
            watcher->removeWatchedFolder(path);
    };
    // The application makes the watcher when the session is restored, in a
    // slot connected before this one.
    if (TorrentFilesWatcher::instance())
        removeAll();
    else
        QObject::connect(session(), &BitTorrent::Session::restored, session(), removeAll, Qt::SingleShotConnection);
}

+ (int64_t)minimumFreeSpace
{
    return SettingsStorage::instance()->loadValue(MinimumFreeSpaceKey, DefaultMinimumFreeSpace);
}

+ (void)setMinimumFreeSpace:(int64_t)bytes
{
    SettingsStorage::instance()->storeValue(MinimumFreeSpaceKey, static_cast<qint64>(bytes));
}

+ (NSArray<NSString *> *)torrentsStoppedForSpace
{
    NSMutableArray<NSString *> *result = [NSMutableArray array];
    for (const QString &id : asConst(SettingsStorage::instance()->loadValue<QStringList>(TorrentsStoppedForSpaceKey)))
        [result addObject:toNS(id)];
    return result;
}

+ (void)setTorrentsStoppedForSpace:(NSArray<NSString *> *)torrentIDs
{
    QStringList ids;
    for (NSString *id in torrentIDs)
        ids.append(toQt(id));
    // QSettings writes an empty list as "@Invalid()".
    if (ids.isEmpty())
        SettingsStorage::instance()->removeValue(TorrentsStoppedForSpaceKey);
    else
        SettingsStorage::instance()->storeValue(TorrentsStoppedForSpaceKey, ids);
}

@end

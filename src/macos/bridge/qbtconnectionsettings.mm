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

#import "qbtconnectionsettings.h"

#include <QStringList>

#include "base/bittorrent/session.h"
#include "base/global.h"
#include "base/settingsstorage.h"
#include "bridgeutils.h"
#include "settingsmacros.h"

using namespace BridgeUtils;

namespace
{
    const QString LegacyBypassKey = u"Quiltbit/Network/AutomaticInterface"_s;
    const QString MigratedToStockKey = u"Quiltbit/Network/MigratedToStock"_s;

    BitTorrent::Session *session()
    {
        return BitTorrent::Session::instance();
    }
}

@implementation QBTConnectionSettings

QBT_BOOL(ipFilteringEnabled, setIpFilteringEnabled, session(), isIPFilteringEnabled, setIPFilteringEnabled)

+ (NSArray<NSString *> *)bannedIPs
{
    const QStringList ips = session()->bannedIPs();
    NSMutableArray<NSString *> *result = [NSMutableArray arrayWithCapacity:ips.size()];
    for (const QString &ip : ips)
        [result addObject:toNS(ip)];
    return result;
}

+ (void)setBannedIPs:(NSArray<NSString *> *)ips
{
    QStringList list;
    list.reserve(ips.count);
    for (NSString *ip in ips)
        list.append(toQt(ip));
    session()->setBannedIPs(list);
}

+ (void)migrateToStockNetworking
{
    auto *storage = SettingsStorage::instance();
    if (storage->loadValue(MigratedToStockKey, false))
        return;

    session()->setNetworkInterface({});
    session()->setNetworkInterfaceName({});
    session()->setNetworkInterfaceAddress({});
    session()->setReannounceWhenAddressChangedEnabled(false);
    storage->removeValue(LegacyBypassKey);
    storage->storeValue(MigratedToStockKey, true);
}

@end

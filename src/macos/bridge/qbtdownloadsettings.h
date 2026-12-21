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

// The rest of the Qt UI's Downloads options, in addition to those in
// QBTSettings. Each setter takes effect at once.

#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface QBTDownloadSettings : NSObject

// Mirrors BitTorrent::TorrentContentLayout: 0 original, 1 create subfolder,
// 2 don't create subfolder.
@property (class, nonatomic) int contentLayout;
@property (class, nonatomic) BOOL addToQueueTop;
// Mirrors BitTorrent::Torrent::StopCondition: 0 none, 1 metadata received,
// 2 files checked.
@property (class, nonatomic) int stopCondition;

// Stops watching every folder for .torrent files, now or, before the
// session is restored, once the watcher exists.
+ (void)removeWatchedFolders;

// The free space, in bytes, that downloads leave on each drive. Quiltbit's
// own setting, kept in the profile.
@property (class, nonatomic) int64_t minimumFreeSpace;
// The torrents stopped because their drive was low on space, to start again
// once there is room. Kept in the profile.
@property (class, nonatomic, copy) NSArray<NSString *> *torrentsStoppedForSpace;

@end

NS_ASSUME_NONNULL_END

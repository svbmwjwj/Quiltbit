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

// The core's storage moves: it moves one torrent at a time, the others wait.
// A move within a volume only renames, so it runs at once beside them.

#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

NS_SWIFT_SENDABLE
@interface QBTMoveJob : NSObject
@property (nonatomic, readonly, copy) NSString *torrentID;
// Where the files are now, and where they go.
@property (nonatomic, readonly, copy) NSString *sourcePath;
@property (nonatomic, readonly, copy) NSString *targetPath;
// The torrent's files as they are named on disk, relative to both paths.
@property (nonatomic, readonly, copy) NSArray<NSString *> *filePaths;
// 0 for a job that runs, then how many jobs wait ahead of this one.
@property (nonatomic, readonly) NSInteger position;
// Within a volume: it runs at once and does not hold up the queue.
@property (nonatomic, readonly) BOOL withinVolume;
@end

@interface QBTMoveQueue : NSObject
// The jobs within a volume, then the queue in the order the core runs it.
@property (class, nonatomic, readonly) NSArray<QBTMoveJob *> *jobs;
@end

NS_ASSUME_NONNULL_END

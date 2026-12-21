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

// Frees the disk space of a torrent's skipped files ("not downloaded"),
// which neither qBittorrent nor libtorrent deletes. Main thread only.
//
// A skipped file that shares no piece with a wanted file is deleted, not
// moved to the Trash, so that its space comes back at once. A skipped file
// that shares its first or last piece with a wanted file keeps the bytes of
// those pieces, which the wanted file's hash check reads; the rest of it is
// deallocated in place (APFS hole punching), so the file keeps its size.
// Whenever that removes data of pieces the torrent has, the torrent is
// rechecked, so that libtorrent forgets those pieces instead of failing to
// read them for peers. The torrent is stopped while its files change and
// started again before the recheck if it was running.
//
// A finished torrent is rechecked only when the user asks for it, since the
// check reads all its data and it does not seed meanwhile; until then only
// space that needs no recheck is freed by itself.
//
// Only paths in the torrent's own file list are touched, never a file that
// another torrent in the session also lists.

#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface QBTSkippedFiles : NSObject

// Frees the space of the torrent's skipped files shortly after this call;
// calls in quick succession are handled together.
+ (void)freeSpaceForTorrent:(NSString *)torrentID;

// Frees the space once the torrent has next finished checking its files, as
// a torrent just added with skipped files does when data already exists.
+ (void)freeSpaceAfterCheckingTorrent:(NSString *)torrentID;

// For a finished torrent, the bytes of skipped files that only freeing with
// a recheck frees; 0 for other torrents.
+ (int64_t)bytesFreedByRecheckForTorrent:(NSString *)torrentID;

// Frees all the space of the torrent's skipped files, rechecking it if need
// be, even if it is finished.
+ (void)freeSpaceWithRecheckForTorrent:(NSString *)torrentID;

// Goes up each time space is freed.
@property (class, readonly) NSInteger changeCount;

@end

NS_ASSUME_NONNULL_END

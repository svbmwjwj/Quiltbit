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

// The Qt UI's Advanced options that the native front-end has no other place
// for. Each setter takes effect at once, except where noted. Units are the
// ones the Qt UI shows; the core may store another one.

#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface QBTAdvancedSettings : NSObject

// Which options the libtorrent in use has, as the Qt UI checks at build time.
// libtorrent 2.0 or later: hashing threads, disk IO type and write-through
// mode; before it: disk cache, disk cache expiry and coalescing.
@property (class, nonatomic, readonly) BOOL usesLibtorrent2;

// qBittorrent section

// Mirrors BitTorrent::TorrentContentRemoveOption: 0 delete, 1 move to trash.
@property (class, nonatomic) int torrentContentRemoveOption;
@property (class, nonatomic) BOOL confirmTorrentRecheck;
@property (class, nonatomic) BOOL recheckTorrentsOnCompletion;
// Milliseconds.
@property (class, nonatomic) int refreshInterval;
@property (class, nonatomic) BOOL confirmRemoveAllTags;
@property (class, nonatomic) BOOL reannounceWhenAddressChanged;

// libtorrent section

@property (class, nonatomic) int asyncIOThreads;
// Minutes between saves of the torrents' resume data; 0 saves only at exit.
@property (class, nonatomic) int saveResumeDataInterval;
@property (class, nonatomic) int hashingThreads;
// Mirrors BitTorrent::DiskIOType: 0 default, 1 memory mapped files,
// 2 POSIX-compliant, 3 simple pread/pwrite, 4 pread/pwrite.
// Takes effect after a restart.
@property (class, nonatomic) int diskIOType;
// Mirror BitTorrent::DiskIOReadMode and DiskIOWriteMode: 0 disable OS cache,
// 1 enable OS cache, 2 write-through (writing only).
@property (class, nonatomic) int diskIOReadMode;
@property (class, nonatomic) int diskIOWriteMode;

@end

NS_ASSUME_NONNULL_END

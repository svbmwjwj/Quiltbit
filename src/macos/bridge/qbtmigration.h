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

// Reads a torrent of another client, qBittorrent or Transmission, and writes
// it as a pair of files for the core's BT_backup folder: <id>.torrent and
// <id>.fastresume. Pure functions of the bytes given; any thread.
//
// The resume data keeps what the other client knew: the pieces it has, so
// that no full check is needed, the cumulative upload and download, the
// dates, the file selection and names, and the per-torrent limits. The
// Transmission mapping follows autobrr/qui's migrate command (GPL-2.0).

#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface QBTMigrationTorrent : NSObject

// The core's ID: the v1 info hash in hex, or the v2 one cut to 20 bytes.
@property (readonly) NSString *torrentID;
@property (readonly) NSString *name;
@property (readonly) BOOL isPrivate;
// Has v2 hashes: whole v2 torrents and hybrids.
@property (readonly) BOOL hasV2;
// Where the files are, or are downloaded to while unfinished.
@property (readonly) NSString *dataPath;
// The wanted files, relative to dataPath, and their sizes.
@property (readonly) NSArray<NSString *> *filePaths;
@property (readonly) NSArray<NSNumber *> *fileSizes;
// Has every piece of its wanted files; any piece at all.
@property (readonly) BOOL isComplete;
@property (readonly) BOOL hasPieces;
@property (readonly) BOOL isStopped;
@property (readonly) int64_t uploaded;
@property (readonly) int64_t downloaded;
@property (readonly) NSString *category;
@property (readonly) NSArray<NSString *> *tags;
// The .torrent file to write.
@property (readonly) NSData *metadata;

// The .fastresume file to write. The torrent keeps its save path in manual
// mode, so that the core never moves its files to a category's folder.
- (NSData *)resumeDataStopped:(BOOL)stopped category:(NSString *)category tags:(NSArray<NSString *> *)tags
    NS_SWIFT_NAME(resumeData(stopped:category:tags:));

@end

@interface QBTMigration : NSObject

// A torrent in qBittorrent's BT_backup folder: its .torrent and .fastresume.
+ (nullable QBTMigrationTorrent *)torrentFromQBittorrentMetadata:(NSData *)metadata
                                                      resumeData:(NSData *)resumeData
                                                           error:(NSError **)error;

@end

@interface QBTMigration (Transmission)

// A torrent in Transmission's Torrents and Resume folders.
+ (nullable QBTMigrationTorrent *)torrentFromTransmissionMetadata:(NSData *)metadata
                                                       resumeData:(NSData *)resumeData
                                                            error:(NSError **)error;

@end

// A torrent's state as qBittorrent's Web API reports it, for a client on
// another computer or one whose files cannot be read.
@interface QBTMigrationRemoteState : NSObject

@property (copy) NSString *savePath;
// One byte for each piece, non-zero when the piece is downloaded
// (torrents/pieceStates).
@property (copy) NSData *pieces;
// For each file in the torrent's order: its path after renaming, relative
// to the save path, and whether it is wanted (torrents/files).
@property (copy) NSArray<NSString *> *filePaths;
@property (copy) NSArray<NSNumber *> *fileWanted;
@property int64_t uploaded;
@property int64_t downloaded;
@property int64_t addedTime;
@property int64_t completedTime;
@property int64_t seedingTime;
@property int64_t activeTime;
// Bytes/s; 0 or less for none.
@property int64_t uploadLimit;
@property int64_t downloadLimit;
// As qBittorrent keeps them: -2 follows the global limit, -1 is none.
@property double ratioLimit;
@property int64_t seedingTimeLimit;
@property BOOL stopped;

@end

@interface QBTMigration (Remote)

+ (nullable QBTMigrationTorrent *)torrentFromQBittorrentMetadata:(NSData *)metadata
                                                     remoteState:(QBTMigrationRemoteState *)state
                                                           error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END

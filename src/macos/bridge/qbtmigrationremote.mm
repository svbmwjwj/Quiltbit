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

// A qBittorrent torrent read through its Web API: the .torrent file it
// exports, and its state, made into resume data as qBittorrent writes it.

#import "qbtmigration.h"
#import "qbtmigrationsupport.h"

#include <algorithm>
#include <cstdint>
#include <string>

#import <Foundation/Foundation.h>

#include <libtorrent/write_resume_data.hpp>

using namespace MigrationSupport;

@implementation QBTMigrationRemoteState
@end

@implementation QBTMigration (Remote)

+ (nullable QBTMigrationTorrent *)torrentFromQBittorrentMetadata:(NSData *)metadata
                                                     remoteState:(QBTMigrationRemoteState *)state
                                                           error:(NSError **)error
{
    const auto info = [self infoFromMetadata:metadata error:error];
    if (!info)
        return nil;
    const std::string savePath = toStdString(state.savePath);
    if (savePath.empty() || (savePath.front() != '/'))
    {
        if (error)
            *error = failure(@"The torrent has no save path on this computer's kind of system.");
        return nil;
    }

    const lt::file_storage &files = info->files();
    const auto fileCount = static_cast<std::size_t>(files.num_files());
    lt::add_torrent_params params;
    params.info_hashes = info->info_hashes();
    params.save_path = savePath;
    if ((state.fileWanted.count == fileCount) && (state.filePaths.count == fileCount))
    {
        params.file_priorities.assign(fileCount, lt::default_priority);
        for (const lt::file_index_t index : files.file_range())
        {
            const auto i = static_cast<std::size_t>(static_cast<int>(index));
            if (!state.fileWanted[i].boolValue)
                params.file_priorities[i] = lt::dont_download;
            const std::string path = toStdString(state.filePaths[i]);
            if (!path.empty() && (path != files.file_path(index)))
                params.renamed_files[index] = path;
        }
    }

    const auto *pieces = static_cast<const unsigned char *>(state.pieces.bytes);
    const int pieceCount = (state.pieces.length == static_cast<NSUInteger>(info->num_pieces())) ? info->num_pieces() : 0;
    params.have_pieces.resize(info->num_pieces(), false);
    for (int piece = 0; piece < pieceCount; ++piece)
    {
        if (pieces[piece] != 0)
            params.have_pieces.set_bit(lt::piece_index_t {piece});
    }

    params.flags = state.stopped ? lt::torrent_flags::paused : lt::torrent_flags::auto_managed;
    params.total_uploaded = state.uploaded;
    params.total_downloaded = state.downloaded;
    params.added_time = state.addedTime;
    params.completed_time = std::max<std::int64_t>(state.completedTime, 0);
    params.seeding_time = static_cast<int>(state.seedingTime);
    params.finished_time = params.seeding_time;
    params.active_time = static_cast<int>(state.activeTime);
    params.upload_limit = (state.uploadLimit > 0) ? static_cast<int>(std::min<std::int64_t>(state.uploadLimit, INT32_MAX)) : -1;
    params.download_limit = (state.downloadLimit > 0) ? static_cast<int>(std::min<std::int64_t>(state.downloadLimit, INT32_MAX)) : -1;
    for (const lt::announce_entry &tracker : info->trackers())
    {
        params.trackers.push_back(tracker.url);
        params.tracker_tiers.push_back(tracker.tier);
    }
    for (const lt::web_seed_entry &seed : info->web_seeds())
        params.url_seeds.push_back(seed.url);

    lt::entry entry = lt::write_resume_data(params);
    entry["qBt-savePath"] = savePath;
    entry["qBt-ratioLimit"] = static_cast<std::int64_t>(state.ratioLimit * 1000);
    entry["qBt-seedingTimeLimit"] = state.seedingTimeLimit;
    entry["qBt-inactiveSeedingTimeLimit"] = -2;
    entry["qBt-contentLayout"] = "Original";
    entry["qBt-firstLastPiecePriority"] = 0;
    entry["qBt-seedStatus"] = completion(*info, params).complete ? 1 : 0;
    return [[QBTMigrationTorrent alloc] initWithInfo:info params:params resume:std::move(entry) metadata:metadata category:@"" tags:@[]];
}

@end

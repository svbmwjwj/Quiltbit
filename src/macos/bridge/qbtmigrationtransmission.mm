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

// Transmission's .resume files, as libtransmission writes them: keys with
// hyphens up to 4.0 and with underscores since, real numbers as strings.

#import "qbtmigration.h"
#import "qbtmigrationsupport.h"

#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <string>
#include <vector>

#import <Foundation/Foundation.h>

#include <libtorrent/bdecode.hpp>
#include <libtorrent/write_resume_data.hpp>

using namespace MigrationSupport;

namespace
{
    // Transmission's blocks, whatever the piece size.
    const std::int64_t TRANSMISSION_BLOCK_SIZE = 16 * 1024;

    // Transmission writes keys with hyphens up to 4.0 and with underscores
    // since.
    lt::bdecode_node find(const lt::bdecode_node &dict, const std::string &key)
    {
        if (dict.type() != lt::bdecode_node::dict_t)
            return {};
        if (lt::bdecode_node node = dict.dict_find(key))
            return node;
        std::string other = key;
        const bool hasHyphen = (key.find('-') != std::string::npos);
        std::replace(other.begin(), other.end(), hasHyphen ? '-' : '_', hasHyphen ? '_' : '-');
        return dict.dict_find(other);
    }

    std::int64_t findInt(const lt::bdecode_node &dict, const std::string &key, const std::int64_t fallback = 0)
    {
        const lt::bdecode_node node = find(dict, key);
        return (node.type() == lt::bdecode_node::int_t) ? node.int_value() : fallback;
    }

    std::string findString(const lt::bdecode_node &dict, const std::string &key)
    {
        const lt::bdecode_node node = find(dict, key);
        return (node.type() == lt::bdecode_node::string_t) ? std::string(node.string_value()) : std::string();
    }

    // Transmission writes real numbers as strings.
    double findReal(const lt::bdecode_node &dict, const std::string &key, const double fallback)
    {
        const lt::bdecode_node node = find(dict, key);
        if (node.type() == lt::bdecode_node::int_t)
            return static_cast<double>(node.int_value());
        if (node.type() == lt::bdecode_node::string_t)
            return std::strtod(std::string(node.string_value()).c_str(), nullptr);
        return fallback;
    }

    std::vector<std::int64_t> findIntList(const lt::bdecode_node &dict, const std::string &key)
    {
        std::vector<std::int64_t> values;
        const lt::bdecode_node node = find(dict, key);
        if (node.type() != lt::bdecode_node::list_t)
            return values;
        for (int i = 0; i < node.list_size(); ++i)
            values.push_back(node.list_int_value_at(i));
        return values;
    }

    std::vector<std::string> findStringList(const lt::bdecode_node &dict, const std::string &key)
    {
        std::vector<std::string> values;
        const lt::bdecode_node node = find(dict, key);
        if (node.type() != lt::bdecode_node::list_t)
            return values;
        for (int i = 0; i < node.list_size(); ++i)
            values.emplace_back(node.list_string_value_at(i));
        return values;
    }

    // A per-torrent limit in bytes/s, or -1 when the torrent has none of its own.
    int transmissionSpeedLimit(const lt::bdecode_node &resume, const std::string &key)
    {
        const lt::bdecode_node limit = find(resume, key);
        if ((findInt(limit, "use-speed-limit") == 0) || (findInt(limit, "use-global-speed-limit") != 0))
            return -1;
        std::int64_t bytes = findInt(limit, "speed-Bps", -1);
        if (bytes < 0)
            bytes = findInt(limit, "speed", -1) * 1000;
        return (bytes > 0) ? static_cast<int>(std::min<std::int64_t>(bytes, INT32_MAX)) : -1;
    }

    // qBittorrent's ratio limit times 1000: -2000 follows the global limit,
    // -1000 is none.
    std::int64_t transmissionRatioLimit(const lt::bdecode_node &resume)
    {
        lt::bdecode_node limit = find(resume, "ratio-limit");
        if (limit.type() != lt::bdecode_node::dict_t)
            limit = find(resume, "seed_ratio_limit");
        switch (findInt(limit, "ratio-mode"))
        {
        case 1:
            {
                double ratio = findReal(limit, "ratio-limit", -1);
                if (ratio < 0)
                    ratio = findReal(limit, "seed_ratio_limit", -1);
                return (ratio >= 0) ? static_cast<std::int64_t>(ratio * 1000) : -2000;
            }
        case 2:
            return -1000;
        default:
            return -2000;
        }
    }

    // The blocks Transmission has, as a function of the block index.
    struct TransmissionBlocks
    {
        enum class Kind { All, None, Raw } kind = Kind::None;
        std::string raw;

        bool has(const std::int64_t block) const
        {
            switch (kind)
            {
            case Kind::All:
                return true;
            case Kind::None:
                return false;
            case Kind::Raw:
                {
                    const auto byte = static_cast<std::size_t>(block / 8);
                    return (byte < raw.size()) && ((static_cast<unsigned char>(raw[byte]) >> (7 - (block % 8))) & 1);
                }
            }
            return false;
        }
    };

    TransmissionBlocks transmissionBlocks(const lt::bdecode_node &resume)
    {
        TransmissionBlocks blocks;
        const lt::bdecode_node progress = find(resume, "progress");
        lt::bdecode_node node = find(progress, "blocks");
        if (node.type() != lt::bdecode_node::string_t)
            node = find(progress, "bitfield");
        if (node.type() != lt::bdecode_node::string_t)
            return blocks;
        const std::string value {node.string_value()};
        if (value == "all")
            blocks.kind = TransmissionBlocks::Kind::All;
        else if (value != "none")
        {
            blocks.kind = TransmissionBlocks::Kind::Raw;
            blocks.raw = value;
        }
        return blocks;
    }
}

@implementation QBTMigration (Transmission)

+ (nullable QBTMigrationTorrent *)torrentFromTransmissionMetadata:(NSData *)metadata
                                                       resumeData:(NSData *)resumeData
                                                            error:(NSError **)error
{
    const auto info = [self infoFromMetadata:metadata error:error];
    if (!info)
        return nil;

    lt::error_code ec;
    const lt::bdecode_node resume = lt::bdecode(span(resumeData), ec);
    if (ec || (resume.type() != lt::bdecode_node::dict_t))
    {
        if (error)
            *error = failure(@"The resume data is damaged.");
        return nil;
    }

    const lt::file_storage &files = info->files();
    lt::add_torrent_params params;
    params.info_hashes = info->info_hashes();
    params.save_path = findString(resume, "destination");
    if (params.save_path.empty() || (params.save_path.front() != '/'))
    {
        if (error)
            *error = failure(@"The resume data has no download folder.");
        return nil;
    }

    // Files not wanted, and file priorities: Transmission's low, normal and
    // high are -1, 0 and 1.
    const std::vector<std::int64_t> notWanted = findIntList(resume, "dnd");
    const std::vector<std::int64_t> priorities = findIntList(resume, "priority");
    const auto fileCount = static_cast<std::size_t>(files.num_files());
    params.file_priorities.assign(fileCount, lt::default_priority);
    for (std::size_t i = 0; i < fileCount; ++i)
    {
        if ((priorities.size() == fileCount) && (priorities[i] > 0))
            params.file_priorities[i] = lt::top_priority;
        if ((notWanted.size() == fileCount) && (notWanted[i] != 0))
            params.file_priorities[i] = lt::dont_download;
    }

    // Files renamed in Transmission.
    const std::vector<std::string> fileNames = findStringList(resume, "files");
    if (fileNames.size() == fileCount)
    {
        for (const lt::file_index_t index : files.file_range())
        {
            const std::string &name = fileNames[static_cast<std::size_t>(static_cast<int>(index))];
            if (!name.empty() && (name != files.file_path(index)))
                params.renamed_files[index] = name;
        }
    }

    // The pieces whose blocks Transmission has all.
    const TransmissionBlocks blocks = transmissionBlocks(resume);
    const std::int64_t totalSize = files.total_size();
    params.have_pieces.resize(info->num_pieces(), false);
    for (int piece = 0; piece < info->num_pieces(); ++piece)
    {
        const std::int64_t start = static_cast<std::int64_t>(piece) * info->piece_length();
        const std::int64_t end = std::min(start + info->piece_length(), totalSize);
        bool has = (end > start);
        for (std::int64_t block = start / TRANSMISSION_BLOCK_SIZE; has && (block <= (end - 1) / TRANSMISSION_BLOCK_SIZE); ++block)
            has = blocks.has(block);
        if (has)
            params.have_pieces.set_bit(lt::piece_index_t {piece});
    }

    const bool paused = (findInt(resume, "paused") != 0);
    params.flags = paused ? lt::torrent_flags::paused : lt::torrent_flags::auto_managed;
    params.total_uploaded = findInt(resume, "uploaded");
    params.total_downloaded = findInt(resume, "downloaded");
    params.added_time = findInt(resume, "added-date");
    params.completed_time = findInt(resume, "done-date");
    params.last_upload = findInt(resume, "activity-date");
    params.last_download = params.last_upload;
    params.seeding_time = static_cast<int>(findInt(resume, "seeding-time-seconds"));
    params.finished_time = params.seeding_time;
    params.active_time = params.seeding_time + static_cast<int>(findInt(resume, "downloading-time-seconds"));
    params.upload_limit = transmissionSpeedLimit(resume, "speed-limit-up");
    params.download_limit = transmissionSpeedLimit(resume, "speed-limit-down");
    for (const lt::announce_entry &tracker : info->trackers())
    {
        params.trackers.push_back(tracker.url);
        params.tracker_tiers.push_back(tracker.tier);
    }
    for (const lt::web_seed_entry &seed : info->web_seeds())
        params.url_seeds.push_back(seed.url);

    // An unfinished torrent may be in Transmission's folder for incomplete
    // downloads.
    const std::string incompleteFolder = findString(resume, "incomplete-dir");
    if (!incompleteFolder.empty() && (incompleteFolder.front() == '/') && !completion(*info, params).complete)
    {
        NSFileManager *fileManager = NSFileManager.defaultManager;
        NSString *top = toNSString(files.file_path(lt::file_index_t {0})).pathComponents.firstObject;
        if (top && ![fileManager fileExistsAtPath:[toNSString(params.save_path) stringByAppendingPathComponent:top]]
            && [fileManager fileExistsAtPath:[toNSString(incompleteFolder) stringByAppendingPathComponent:top]])
        {
            params.save_path = incompleteFolder;
        }
    }

    lt::entry entry = lt::write_resume_data(params);
    const std::string name = findString(resume, "name");
    if (!name.empty() && (name != info->name()))
    {
        entry["qBt-name"] = name;
        params.name = name;
    }
    entry["qBt-savePath"] = params.save_path;
    entry["qBt-ratioLimit"] = transmissionRatioLimit(resume);
    entry["qBt-seedingTimeLimit"] = -2;
    entry["qBt-inactiveSeedingTimeLimit"] = -2;
    entry["qBt-contentLayout"] = "Original";
    entry["qBt-firstLastPiecePriority"] = 0;

    const Completion state = completion(*info, params);
    entry["qBt-seedStatus"] = state.complete ? 1 : 0;
    NSMutableArray<NSString *> *labels = [NSMutableArray array];
    for (const std::string &label : findStringList(resume, "labels"))
    {
        if (!label.empty())
            [labels addObject:toNSString(label)];
    }
    return [[QBTMigrationTorrent alloc] initWithInfo:info params:params resume:std::move(entry) metadata:metadata category:@"" tags:labels];
}

@end

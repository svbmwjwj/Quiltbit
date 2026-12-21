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

#import "qbtmigration.h"
#import "qbtmigrationsupport.h"

#include <iterator>
#include <utility>
#include <vector>

#include <libtorrent/bdecode.hpp>
#include <libtorrent/bencode.hpp>
#include <libtorrent/read_resume_data.hpp>

using namespace MigrationSupport;

@implementation QBTMigrationTorrent
{
    std::shared_ptr<const lt::torrent_info> _info;
    // The resume data as it goes into the file, but for what
    // -resumeDataStopped:category:tags: sets.
    lt::entry _resume;
}

- (instancetype)initWithInfo:(std::shared_ptr<const lt::torrent_info>)info
                      params:(const lt::add_torrent_params &)params
                      resume:(lt::entry)resume
                    metadata:(NSData *)metadata
                    category:(NSString *)category
                        tags:(NSArray<NSString *> *)tags
{
    self = [super init];
    if (!self)
        return nil;

    _info = std::move(info);
    _resume = std::move(resume);
    _metadata = metadata;
    _category = category;
    _tags = tags;

    const lt::info_hash_t hashes = _info->info_hashes();
    _torrentID = hashes.has_v1() ? toHex(hashes.v1, 20) : toHex(hashes.v2, 20);
    _hasV2 = hashes.has_v2();
    _isPrivate = _info->priv();
    _name = params.name.empty() ? toNSString(_info->name()) : toNSString(params.name);
    _dataPath = toNSString(params.save_path);
    _uploaded = params.total_uploaded;
    _downloaded = params.total_downloaded;
    _isStopped = (params.flags & lt::torrent_flags::paused) && !(params.flags & lt::torrent_flags::auto_managed);

    const lt::file_storage &files = _info->files();
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    NSMutableArray<NSNumber *> *sizes = [NSMutableArray array];
    for (const lt::file_index_t index : files.file_range())
    {
        if (files.pad_file_at(index) || (files.file_size(index) == 0))
            continue;
        const auto priorityIndex = static_cast<std::size_t>(static_cast<int>(index));
        if ((priorityIndex < params.file_priorities.size()) && (params.file_priorities[priorityIndex] == lt::dont_download))
            continue;
        const auto renamed = params.renamed_files.find(index);
        [paths addObject:toNSString((renamed != params.renamed_files.end()) ? renamed->second : files.file_path(index))];
        [sizes addObject:@(files.file_size(index))];
    }
    const Completion state = completion(*_info, params);
    _filePaths = paths;
    _fileSizes = sizes;
    _isComplete = state.complete;
    _hasPieces = state.any;
    return self;
}

- (NSData *)resumeDataStopped:(BOOL)stopped category:(NSString *)category tags:(NSArray<NSString *> *)tags
{
    lt::entry resume = _resume;
    if (stopped)
    {
        resume["paused"] = 1;
        resume["auto_managed"] = 0;
    }
    else if (_isStopped)
    {
        resume["paused"] = 0;
        resume["auto_managed"] = 1;
    }
    resume["qBt-category"] = toStdString(category);
    lt::entry::list_type tagList;
    for (NSString *tag in tags)
        tagList.emplace_back(toStdString(tag));
    resume["qBt-tags"] = tagList;

    std::vector<char> buffer;
    lt::bencode(std::back_inserter(buffer), resume);
    return [NSData dataWithBytes:buffer.data() length:buffer.size()];
}

@end

@implementation QBTMigration

+ (std::shared_ptr<const lt::torrent_info>)infoFromMetadata:(NSData *)metadata error:(NSError **)error
{
    lt::error_code ec;
    const lt::bdecode_node root = lt::bdecode(span(metadata), ec);
    if (ec || (root.type() != lt::bdecode_node::dict_t))
    {
        if (error)
            *error = failure(@"The torrent file is damaged.");
        return nullptr;
    }
    auto info = std::make_shared<const lt::torrent_info>(root, ec);
    if (ec)
    {
        if (error)
            *error = failure(@"The torrent file is damaged.");
        return nullptr;
    }
    return info;
}

+ (nullable QBTMigrationTorrent *)torrentFromQBittorrentMetadata:(NSData *)metadata
                                                      resumeData:(NSData *)resumeData
                                                           error:(NSError **)error
{
    const auto info = [self infoFromMetadata:metadata error:error];
    if (!info)
        return nil;

    lt::error_code ec;
    const lt::bdecode_node root = lt::bdecode(span(resumeData), ec);
    if (ec || (root.type() != lt::bdecode_node::dict_t))
    {
        if (error)
            *error = failure(@"The resume data is damaged.");
        return nil;
    }
    lt::add_torrent_params params = lt::read_resume_data(root, ec);
    if (ec || params.save_path.empty())
    {
        if (error)
            *error = failure(@"The resume data is damaged.");
        return nil;
    }
    const lt::info_hash_t hashes = info->info_hashes();
    if ((params.info_hashes.has_v1() && (params.info_hashes.v1 != hashes.v1))
        || (params.info_hashes.has_v2() && (params.info_hashes.v2 != hashes.v2)))
    {
        if (error)
            *error = failure(@"The resume data belongs to another torrent.");
        return nil;
    }

    lt::entry resume = root;
    // A torrent in automatic mode takes its category's folder, which may
    // differ here: keep its files where they are.
    if (root.dict_find_string_value("qBt-savePath").empty())
    {
        resume["qBt-savePath"] = params.save_path;
        resume["qBt-downloadPath"] = std::string();
    }

    NSMutableArray<NSString *> *tags = [NSMutableArray array];
    const lt::bdecode_node tagsNode = root.dict_find_list("qBt-tags");
    for (int i = 0; tagsNode && (i < tagsNode.list_size()); ++i)
        [tags addObject:toNSString(tagsNode.list_string_value_at(i))];

    params.name = std::string(root.dict_find_string_value("qBt-name"));
    return [[QBTMigrationTorrent alloc] initWithInfo:info params:params resume:std::move(resume) metadata:metadata
            category:toNSString(root.dict_find_string_value("qBt-category")) tags:tags];
}

@end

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

// What the readers of other clients' torrents share. Objective-C++ only.

#pragma once

#import "qbtmigration.h"

#include <cstdint>
#include <memory>
#include <string>

#include <libtorrent/add_torrent_params.hpp>
#include <libtorrent/entry.hpp>
#include <libtorrent/torrent_flags.hpp>
#include <libtorrent/torrent_info.hpp>

namespace MigrationSupport
{
    // From std::string or libtorrent's string_view.
    template <typename Text>
    inline NSString *toNSString(const Text &value)
    {
        NSString *string = [[NSString alloc] initWithBytes:value.data() length:value.size() encoding:NSUTF8StringEncoding];
        return string ? string : @"";
    }

    inline std::string toStdString(NSString *value)
    {
        const char *text = value.UTF8String;
        return text ? text : "";
    }

    template <typename Hash>
    inline NSString *toHex(const Hash &hash, const int length)
    {
        NSMutableString *hex = [NSMutableString stringWithCapacity:length * 2];
        const auto *bytes = reinterpret_cast<const unsigned char *>(hash.data());
        for (int i = 0; i < length; ++i)
            [hex appendFormat:@"%02x", bytes[i]];
        return hex;
    }

    inline NSError *failure(NSString *message)
    {
        return [NSError errorWithDomain:@"QBTMigration" code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
    }

    inline lt::span<const char> span(NSData *data)
    {
        return {static_cast<const char *>(data.bytes), static_cast<std::ptrdiff_t>(data.length)};
    }

    struct Completion
    {
        bool complete = true;
        bool any = false;
    };

    // Whether the torrent has every piece of its wanted files, and any piece.
    inline Completion completion(const lt::torrent_info &info, const lt::add_torrent_params &params)
    {
        if (params.flags & lt::torrent_flags::seed_mode)
            return {true, true};
        Completion result;
        for (int piece = 0; piece < params.have_pieces.size(); ++piece)
        {
            if (params.have_pieces.get_bit(lt::piece_index_t {piece}))
            {
                result.any = true;
                break;
            }
        }
        const lt::file_storage &files = info.files();
        for (const lt::file_index_t index : files.file_range())
        {
            if (!result.complete)
                break;
            if (files.pad_file_at(index) || (files.file_size(index) == 0))
                continue;
            const auto priorityIndex = static_cast<std::size_t>(static_cast<int>(index));
            if ((priorityIndex < params.file_priorities.size()) && (params.file_priorities[priorityIndex] == lt::dont_download))
                continue;
            const int firstPiece = static_cast<int>(files.map_file(index, 0, 1).piece);
            const std::int64_t lastByte = files.file_offset(index) + files.file_size(index) - 1;
            const int lastPiece = static_cast<int>(lastByte / files.piece_length());
            for (int piece = firstPiece; result.complete && (piece <= lastPiece); ++piece)
                result.complete = (piece < params.have_pieces.size()) && params.have_pieces.get_bit(lt::piece_index_t {piece});
        }
        return result;
    }
}

@interface QBTMigrationTorrent ()

- (instancetype)initWithInfo:(std::shared_ptr<const lt::torrent_info>)info
                      params:(const lt::add_torrent_params &)params
                      resume:(lt::entry)resume
                    metadata:(NSData *)metadata
                    category:(NSString *)category
                        tags:(NSArray<NSString *> *)tags;

@end

@interface QBTMigration ()

+ (std::shared_ptr<const lt::torrent_info>)infoFromMetadata:(NSData *)metadata error:(NSError **)error;

@end

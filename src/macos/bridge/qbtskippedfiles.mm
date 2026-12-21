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

#import "qbtskippedfiles.h"

#include <algorithm>
#include <functional>
#include <iterator>
#include <optional>

#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include <QBitArray>
#include <QFile>
#include <QList>
#include <QObject>
#include <QSet>
#include <QTimer>

#include <libtorrent/torrent_handle.hpp>
#include <libtorrent/torrent_status.hpp>

#include "base/bittorrent/downloadpriority.h"
#include "base/bittorrent/session.h"
#include "base/bittorrent/torrent.h"
#include "base/bittorrent/torrentimpl.h"
#include "base/bittorrent/torrentinfo.h"
#include "base/global.h"
#include "base/logger.h"
#include "base/path.h"
#include "base/utils/fs.h"
#include "base/utils/misc.h"
#include "bridgeutils.h"

using namespace BridgeUtils;

namespace
{
    // How long to wait for more priority changes before acting on them.
    const int DebounceMs = 1000;
    // How often to look again while the torrent checks or moves its files.
    const int RetryMs = 2000;
    // F_PUNCHHOLE wants offsets and lengths in whole allocation blocks.
    const qint64 BlockSize = 4096;

    struct Removal
    {
        int fileIndex;
        // The file's data is in pieces the torrent has.
        bool needsRecheck;
        qint64 bytes;
    };

    struct Hole
    {
        int fileIndex;
        qint64 offset;
        qint64 length;
        // The range has data of pieces the torrent has.
        bool needsRecheck;
        qint64 bytes;
    };

    struct Plan
    {
        // Skipped files that share no piece with a wanted file.
        QList<Removal> removals;
        // The parts of skipped files that wanted files don't need.
        QList<Hole> holes;

        bool isEmpty() const
        {
            return removals.isEmpty() && holes.isEmpty();
        }

        // Data of pieces the torrent has goes away.
        bool needsRecheck() const
        {
            return std::ranges::any_of(removals, &Removal::needsRecheck)
                || std::ranges::any_of(holes, &Hole::needsRecheck);
        }

        qint64 bytesNeedingRecheck() const
        {
            qint64 bytes = 0;
            for (const Removal &removal : removals)
                bytes += removal.needsRecheck ? removal.bytes : 0;
            for (const Hole &hole : holes)
                bytes += hole.needsRecheck ? hole.bytes : 0;
            return bytes;
        }

        // Only what frees space without a recheck.
        Plan withoutRecheck() const
        {
            Plan plan;
            std::ranges::copy_if(removals, std::back_inserter(plan.removals), std::not_fn(&Removal::needsRecheck));
            std::ranges::copy_if(holes, std::back_inserter(plan.holes), std::not_fn(&Hole::needsRecheck));
            return plan;
        }
    };

    QObject *context()
    {
        static auto *object = new QObject;
        return object;
    }

    QSet<BitTorrent::TorrentID> &scheduled()
    {
        static QSet<BitTorrent::TorrentID> ids;
        return ids;
    }

    QSet<BitTorrent::TorrentID> &awaitingCheck()
    {
        static QSet<BitTorrent::TorrentID> ids;
        return ids;
    }

    // Finished torrents the user agreed to recheck to free their space.
    QSet<BitTorrent::TorrentID> &recheckAllowed()
    {
        static QSet<BitTorrent::TorrentID> ids;
        return ids;
    }

    // Counts the times space was freed, so that views know to look again.
    NSInteger changeCount = 0;

    QByteArray nativePath(const Path &path)
    {
        return QFile::encodeName(path.data());
    }

    bool hasAnyPiece(const QBitArray &pieces, const int first, const int last)
    {
        for (int i = first; (i <= last) && (i < pieces.size()); ++i)
        {
            if (pieces.testBit(i))
                return true;
        }
        return false;
    }

    // The files other torrents list, lowercased, since APFS volumes are
    // usually case-insensitive.
    QSet<QString> otherTorrentsFiles(const BitTorrent::Torrent *torrent)
    {
        QSet<QString> result;
        for (const BitTorrent::Torrent *other : asConst(BitTorrent::Session::instance()->torrents()))
        {
            if ((other == torrent) || !other->hasMetadata())
                continue;
            const Path location = other->actualStorageLocation();
            for (const Path &path : asConst(other->actualFilePaths()))
                result.insert((location / path).data().toLower());
        }
        return result;
    }

    // The bytes of the file allocated in [begin, end).
    qint64 allocatedBytes(const Path &path, const qint64 begin, const qint64 end)
    {
        const int fd = ::open(nativePath(path).constData(), O_RDONLY);
        if (fd < 0)
            return 0;
        qint64 bytes = 0;
        off_t position = begin;
        while (position < end)
        {
            const off_t data = ::lseek(fd, position, SEEK_DATA);
            if ((data < 0) || (data >= end))
                break;
            off_t hole = ::lseek(fd, data, SEEK_HOLE);
            if (hole < 0)
                hole = end;
            bytes += std::min<qint64>(hole, end) - data;
            position = hole;
        }
        ::close(fd);
        return bytes;
    }

    qint64 allocatedSize(const Path &path)
    {
        struct stat info {};
        if (::lstat(nativePath(path).constData(), &info) != 0)
            return 0;
        return static_cast<qint64>(info.st_blocks) * 512;
    }

    Plan makePlan(const BitTorrent::Torrent *torrent)
    {
        Plan plan;
        const BitTorrent::TorrentInfo info = torrent->info();
        const QList<BitTorrent::DownloadPriority> priorities = torrent->filePriorities();
        const int count = info.filesCount();
        if (!info.isValid() || (priorities.size() != count))
            return plan;

        // The pieces wanted files need, whole: their hash covers every file
        // they overlap.
        QBitArray needed {info.piecesCount()};
        for (int i = 0; i < count; ++i)
        {
            if ((priorities[i] == BitTorrent::DownloadPriority::Ignored) || (info.fileSize(i) <= 0))
                continue;
            for (const int piece : info.filePieces(i))
                needed.setBit(piece);
        }

        const QBitArray have = torrent->pieces();
        const qint64 pieceLength = info.pieceLength();
        const Path location = torrent->actualStorageLocation();
        const QString locationPrefix = location.data() + u'/';
        const PathList paths = torrent->actualFilePaths();
        std::optional<QSet<QString>> otherFiles;
        for (int i = 0; (i < count) && (i < paths.size()); ++i)
        {
            const qint64 size = info.fileSize(i);
            if ((priorities[i] != BitTorrent::DownloadPriority::Ignored) || (size <= 0))
                continue;

            const Path path = location / paths[i];
            if (!path.data().startsWith(locationPrefix))
                continue;
            struct stat stat {};
            if ((::lstat(nativePath(path).constData(), &stat) != 0) || !S_ISREG(stat.st_mode) || (stat.st_blocks == 0))
                continue;
            if (!otherFiles)
                otherFiles = otherTorrentsFiles(torrent);
            if (otherFiles->contains(path.data().toLower()))
                continue;

            const BitTorrent::TorrentInfo::PieceRange pieces = info.filePieces(i);
            const bool keepsFirst = needed.testBit(pieces.first());
            const bool keepsLast = needed.testBit(pieces.last());
            if (!keepsFirst && !keepsLast)
            {
                // Pieces between a file's first and last lie in that file
                // alone, so no wanted file needs any of this one.
                plan.removals.append({.fileIndex = i, .needsRecheck = hasAnyPiece(have, pieces.first(), pieces.last())
                        , .bytes = static_cast<qint64>(stat.st_blocks) * 512});
                continue;
            }

            const int freeFirst = keepsFirst ? (pieces.first() + 1) : pieces.first();
            const int freeLast = keepsLast ? (pieces.last() - 1) : pieces.last();
            if (freeFirst > freeLast)
                continue;
            const qint64 fileOffset = info.fileOffset(i);
            qint64 begin = std::max<qint64>(0, (freeFirst * pieceLength) - fileOffset);
            qint64 end = std::min(size, ((freeLast + 1) * pieceLength) - fileOffset);
            begin = ((begin + BlockSize - 1) / BlockSize) * BlockSize;
            end = (end / BlockSize) * BlockSize;
            if (end <= begin)
                continue;
            const qint64 bytes = allocatedBytes(path, begin, end);
            if (bytes == 0)
                continue;
            plan.holes.append({.fileIndex = i, .offset = begin, .length = (end - begin)
                    , .needsRecheck = hasAnyPiece(have, freeFirst, freeLast), .bytes = bytes});
        }
        return plan;
    }

    void apply(BitTorrent::Torrent *torrent, const Plan &plan)
    {
        auto *impl = static_cast<BitTorrent::TorrentImpl *>(torrent);
        const bool wasRunning = !torrent->isStopped();
        const bool wasForced = torrent->isForced();
        const int queuePosition = torrent->queuePosition();
        const bool needsRecheck = plan.needsRecheck();
        if (needsRecheck && wasRunning)
        {
            // No peer may read the pieces while they go away. status() runs
            // on libtorrent's network thread after the pause, so once it
            // returns, the peers are disconnected.
            torrent->stop();
            impl->nativeHandle().status({});
        }

        const Path location = torrent->actualStorageLocation();
        const PathList paths = torrent->actualFilePaths();
        qint64 freed = 0;
        int deleted = 0;
        for (const Removal &removal : plan.removals)
        {
            const Path path = location / paths[removal.fileIndex];
            const qint64 size = allocatedSize(path);
            if (const auto result = Utils::Fs::removeFile(path); !result)
            {
                LogMsg(u"Could not delete skipped file \"%1\": %2"_s.arg(path.toString(), result.error()), Log::WARNING);
                continue;
            }
            freed += size;
            ++deleted;
        }

        int punched = 0;
        for (const Hole &hole : plan.holes)
        {
            const Path path = location / paths[hole.fileIndex];
            const qint64 before = allocatedSize(path);
            const int fd = ::open(nativePath(path).constData(), O_RDWR);
            if (fd < 0)
                continue;
            fpunchhole_t args {};
            args.fp_offset = hole.offset;
            args.fp_length = hole.length;
            const int result = ::fcntl(fd, F_PUNCHHOLE, &args);
            const int error = errno;
            ::close(fd);
            if (result != 0)
            {
                LogMsg(u"Could not free the unshared part of skipped file \"%1\": %2"_s.arg(path.toString(), QString::fromLocal8Bit(::strerror(error))), Log::WARNING);
                continue;
            }
            freed += std::max<qint64>(0, before - allocatedSize(path));
            ++punched;
        }

        // Closes libtorrent's handles to the deleted files, which would keep
        // their space in use.
        impl->nativeHandle().flush_cache();

        if (needsRecheck)
        {
            if (wasRunning)
                torrent->start(wasForced ? BitTorrent::TorrentOperatingMode::Forced : BitTorrent::TorrentOperatingMode::AutoManaged);
            torrent->forceRecheck();
            // libtorrent moves a rechecked download to the end of the queue.
            if (queuePosition >= 0)
                impl->nativeHandle().queue_position_set(lt::queue_position_t {queuePosition});
        }

        ++changeCount;
        LogMsg(u"Freed %1 of skipped files in \"%2\": %3 deleted, %4 kept only where they share pieces with wanted files.%5"_s
                .arg(Utils::Misc::friendlyUnit(freed), torrent->name(), QString::number(deleted), QString::number(punched)
                    , (needsRecheck ? u" Rechecking the torrent."_s : QString())));
    }

    void schedule(const BitTorrent::TorrentID &id, int delay);

    void run(const BitTorrent::TorrentID &id)
    {
        scheduled().remove(id);
        BitTorrent::Torrent *torrent = BitTorrent::Session::instance()->getTorrent(id);
        if (!torrent || !torrent->hasMetadata() || torrent->hasMissingFiles())
        {
            recheckAllowed().remove(id);
            return;
        }
        if (torrent->isChecking() || torrent->isMoving())
        {
            schedule(id, RetryMs);
            return;
        }

        // Rechecking a finished torrent reads all its data and stops it
        // seeding meanwhile, so that waits for the user to agree.
        const bool mayRecheck = recheckAllowed().remove(id) || !torrent->isFinished();
        Plan plan = makePlan(torrent);
        if (!mayRecheck)
            plan = plan.withoutRecheck();
        if (!plan.isEmpty())
            apply(torrent, plan);
    }

    void schedule(const BitTorrent::TorrentID &id, const int delay)
    {
        if (scheduled().contains(id))
            return;
        scheduled().insert(id);
        QTimer::singleShot(delay, context(), [id] { run(id); });
    }

    void watchChecks()
    {
        static bool isWatching = false;
        if (isWatching)
            return;
        isWatching = true;
        auto *session = BitTorrent::Session::instance();
        QObject::connect(session, &BitTorrent::Session::torrentFinishedChecking, context()
                , [](BitTorrent::Torrent *torrent)
        {
            if (awaitingCheck().remove(torrent->id()))
                schedule(torrent->id(), 0);
        });
        QObject::connect(session, &BitTorrent::Session::torrentAboutToBeRemoved, context()
                , [](BitTorrent::Torrent *torrent)
        {
            awaitingCheck().remove(torrent->id());
            recheckAllowed().remove(torrent->id());
        });
    }
}

@implementation QBTSkippedFiles

+ (void)freeSpaceForTorrent:(NSString *)torrentID
{
    schedule(BitTorrent::TorrentID::fromString(toQt(torrentID)), DebounceMs);
}

+ (void)freeSpaceAfterCheckingTorrent:(NSString *)torrentID
{
    watchChecks();
    awaitingCheck().insert(BitTorrent::TorrentID::fromString(toQt(torrentID)));
}

+ (int64_t)bytesFreedByRecheckForTorrent:(NSString *)torrentID
{
    const BitTorrent::Torrent *torrent = BitTorrent::Session::instance()->getTorrent(BitTorrent::TorrentID::fromString(toQt(torrentID)));
    if (!torrent || !torrent->hasMetadata() || !torrent->isFinished() || torrent->hasMissingFiles())
        return 0;
    return makePlan(torrent).bytesNeedingRecheck();
}

+ (void)freeSpaceWithRecheckForTorrent:(NSString *)torrentID
{
    watchChecks();
    const auto id = BitTorrent::TorrentID::fromString(toQt(torrentID));
    recheckAllowed().insert(id);
    schedule(id, 0);
}

+ (NSInteger)changeCount
{
    return changeCount;
}

@end

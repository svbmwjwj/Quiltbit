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

#include "qbtprivateonly.h"

#include <cmath>
#include <optional>

#include <QObject>
#include <QStringList>

#include "base/bittorrent/infohash.h"
#include "base/bittorrent/session.h"
#include "base/bittorrent/sharelimits.h"
#include "base/bittorrent/torrent.h"
#include "base/global.h"
#include "base/logger.h"
#include "base/preferences.h"
#include "base/settingsstorage.h"
#include "corefeatureflags.h"
#include "qbtentry.h"

namespace
{
    const QString TorrentModeKey = u"Quiltbit/TorrentMode"_s;
    const QString PublicRatioLimitKey = u"Quiltbit/PublicRatioLimit"_s;
    const QString PublicSeedingTimeLimitKey = u"Quiltbit/PublicSeedingTimeLimit"_s;
    const QString PublicInactiveSeedingTimeLimitKey = u"Quiltbit/PublicInactiveSeedingTimeLimit"_s;

    std::optional<PrivateOnly::TorrentMode> g_startupMode;

    bool ratioMatches(const double a, const double b)
    {
        return std::abs(a - b) < 1e-6;
    }

    double torrentRatioLimit(const BitTorrent::Torrent *torrent)
    {
#if QBT_HAS_CORE_5_3_FEATURES
        return torrent->shareLimits().ratioLimit;
#else
        return torrent->ratioLimit();
#endif
    }

    int torrentSeedingTimeLimit(const BitTorrent::Torrent *torrent)
    {
#if QBT_HAS_CORE_5_3_FEATURES
        return torrent->shareLimits().seedingTimeLimit;
#else
        return torrent->seedingTimeLimit();
#endif
    }

    int torrentInactiveSeedingTimeLimit(const BitTorrent::Torrent *torrent)
    {
#if QBT_HAS_CORE_5_3_FEATURES
        return torrent->shareLimits().inactiveSeedingTimeLimit;
#else
        return torrent->inactiveSeedingTimeLimit();
#endif
    }

    void setTorrentRatioLimit(BitTorrent::Torrent *torrent, const double limit)
    {
#if QBT_HAS_CORE_5_3_FEATURES
        BitTorrent::ShareLimits limits = torrent->shareLimits();
        limits.ratioLimit = limit;
        torrent->setShareLimits(limits);
#else
        torrent->setRatioLimit(limit);
#endif
    }

    void setTorrentSeedingTimeLimit(BitTorrent::Torrent *torrent, const int minutes)
    {
#if QBT_HAS_CORE_5_3_FEATURES
        BitTorrent::ShareLimits limits = torrent->shareLimits();
        limits.seedingTimeLimit = minutes;
        torrent->setShareLimits(limits);
#else
        torrent->setSeedingTimeLimit(minutes);
#endif
    }

    void setTorrentInactiveSeedingTimeLimit(BitTorrent::Torrent *torrent, const int minutes)
    {
#if QBT_HAS_CORE_5_3_FEATURES
        BitTorrent::ShareLimits limits = torrent->shareLimits();
        limits.inactiveSeedingTimeLimit = minutes;
        torrent->setShareLimits(limits);
#else
        torrent->setInactiveSeedingTimeLimit(minutes);
#endif
    }

    void applyPublicLimitsToNewTorrent(BitTorrent::Torrent *torrent)
    {
        if (ratioMatches(torrentRatioLimit(torrent), BitTorrent::DEFAULT_RATIO_LIMIT))
            setTorrentRatioLimit(torrent, PrivateOnly::publicRatioLimit());
        if (torrentSeedingTimeLimit(torrent) == BitTorrent::DEFAULT_SEEDING_TIME_LIMIT)
            setTorrentSeedingTimeLimit(torrent, PrivateOnly::publicSeedingTimeLimit());
        if (torrentInactiveSeedingTimeLimit(torrent) == BitTorrent::DEFAULT_SEEDING_TIME_LIMIT)
            setTorrentInactiveSeedingTimeLimit(torrent, PrivateOnly::publicInactiveSeedingTimeLimit());
    }

    void restorePrivateLimitsIfMatchingPublic(BitTorrent::Torrent *torrent)
    {
        if (ratioMatches(torrentRatioLimit(torrent), PrivateOnly::publicRatioLimit()))
            setTorrentRatioLimit(torrent, BitTorrent::DEFAULT_RATIO_LIMIT);
        if (torrentSeedingTimeLimit(torrent) == PrivateOnly::publicSeedingTimeLimit())
            setTorrentSeedingTimeLimit(torrent, BitTorrent::DEFAULT_SEEDING_TIME_LIMIT);
        if (torrentInactiveSeedingTimeLimit(torrent) == PrivateOnly::publicInactiveSeedingTimeLimit())
            setTorrentInactiveSeedingTimeLimit(torrent, BitTorrent::DEFAULT_SEEDING_TIME_LIMIT);
    }

    // Turns off what the mode keeps off, in case the Web API turned it on.
    void enforceLockedSettings()
    {
        auto *session = BitTorrent::Session::instance();
        QStringList reset;
        if (session->isAnonymousModeEnabled())
        {
            session->setAnonymousModeEnabled(false);
            reset << u"anonymous mode"_s;
        }
        if (!PrivateOnly::isBTMode())
        {
            if (session->isDHTEnabled())
            {
                session->setDHTEnabled(false);
                reset << u"DHT"_s;
            }
            if (session->isPeXEnabled())
            {
                session->setPeXEnabled(false);
                reset << u"PeX"_s;
            }
            if (session->isLSDEnabled())
            {
                session->setLSDEnabled(false);
                reset << u"LSD"_s;
            }
            if (session->isAddTrackersEnabled())
            {
                session->setAddTrackersEnabled(false);
                reset << u"added trackers"_s;
            }
            if (session->isAddTrackersFromURLEnabled())
            {
                session->setAddTrackersFromURLEnabled(false);
                reset << u"added trackers from URL"_s;
            }
        }
        if (!reset.isEmpty())
            LogMsg(u"Turned off again, as Quiltbit keeps them off: %1."_s.arg(reset.join(u", "_s)), Log::WARNING);
    }
}

void qbt_macos_enforce_private_only(void)
{
    auto *storage = SettingsStorage::instance();
    if (!storage->hasKey(TorrentModeKey))
    {
        // New profiles start in BT mode. Builds before that started in PT mode
        // and stored the mode only when it was changed, but they stored
        // DHTEnabled at every start: a profile that has it keeps PT mode.
        const bool isExistingProfile = storage->hasKey(u"BitTorrent/Session/DHTEnabled"_s);
        storage->storeValue(TorrentModeKey, static_cast<int>(isExistingProfile
            ? PrivateOnly::TorrentMode::PT : PrivateOnly::TorrentMode::BT));
    }

    const PrivateOnly::TorrentMode startupMode = PrivateOnly::mode();
    g_startupMode = startupMode;
    const bool bt = (startupMode == PrivateOnly::TorrentMode::BT);

    // The keys SessionImpl reads its settings from.
    storage->storeValue(u"BitTorrent/Session/DHTEnabled"_s, bt);
    storage->storeValue(u"BitTorrent/Session/PeXEnabled"_s, bt);
    storage->storeValue(u"BitTorrent/Session/LSDEnabled"_s, bt);
    storage->storeValue(u"BitTorrent/Session/AnonymousModeEnabled"_s, false);
    if (!bt)
    {
        storage->storeValue(u"BitTorrent/Session/AddTrackersEnabled"_s, false);
        storage->storeValue(u"BitTorrent/Session/AddTrackersFromURLEnabled"_s, false);
    }
}

PrivateOnly::TorrentMode PrivateOnly::mode()
{
    return (SettingsStorage::instance()->loadValue<int>(TorrentModeKey, 0) == 1)
        ? TorrentMode::BT
        : TorrentMode::PT;
}

bool PrivateOnly::isBTMode()
{
    return mode() == TorrentMode::BT;
}

bool PrivateOnly::isPexRestartRequired()
{
    return g_startupMode.has_value() && (*g_startupMode != mode());
}

void PrivateOnly::setMode(const TorrentMode newMode)
{
    SettingsStorage::instance()->storeValue(TorrentModeKey, static_cast<int>(newMode));
    const bool bt = (newMode == TorrentMode::BT);

    if (auto *session = BitTorrent::Session::instance())
    {
        session->setDHTEnabled(bt);
        session->setPeXEnabled(bt);
        session->setLSDEnabled(bt);
        session->setAnonymousModeEnabled(false);
        if (!bt)
        {
            session->setAddTrackersEnabled(false);
            session->setAddTrackersFromURLEnabled(false);
            stopPublicTorrents();
        }
    }
}

bool PrivateOnly::isAllowed(const BitTorrent::Torrent *torrent)
{
    return torrent->hasMetadata() && torrent->isPrivate();
}

double PrivateOnly::publicRatioLimit()
{
    return SettingsStorage::instance()->loadValue<double>(PublicRatioLimitKey, BitTorrent::NO_RATIO_LIMIT);
}

void PrivateOnly::setPublicRatioLimit(const double limit)
{
    const double previous = publicRatioLimit();
    const double next = (limit >= 0) ? limit : BitTorrent::NO_RATIO_LIMIT;
    if (ratioMatches(previous, next))
        return;

    SettingsStorage::instance()->storeValue(PublicRatioLimitKey, next);
    if (auto *session = BitTorrent::Session::instance())
    {
        for (BitTorrent::Torrent *torrent : asConst(session->torrents()))
        {
            if (!isAllowed(torrent) && ratioMatches(torrentRatioLimit(torrent), previous))
                setTorrentRatioLimit(torrent, next);
        }
    }
}

int PrivateOnly::publicSeedingTimeLimit()
{
    return SettingsStorage::instance()->loadValue<int>(PublicSeedingTimeLimitKey, BitTorrent::NO_SEEDING_TIME_LIMIT);
}

void PrivateOnly::setPublicSeedingTimeLimit(const int minutes)
{
    const int previous = publicSeedingTimeLimit();
    const int next = (minutes >= 0) ? minutes : BitTorrent::NO_SEEDING_TIME_LIMIT;
    if (previous == next)
        return;

    SettingsStorage::instance()->storeValue(PublicSeedingTimeLimitKey, next);
    if (auto *session = BitTorrent::Session::instance())
    {
        for (BitTorrent::Torrent *torrent : asConst(session->torrents()))
        {
            if (!isAllowed(torrent) && (torrentSeedingTimeLimit(torrent) == previous))
                setTorrentSeedingTimeLimit(torrent, next);
        }
    }
}

int PrivateOnly::publicInactiveSeedingTimeLimit()
{
    return SettingsStorage::instance()->loadValue<int>(PublicInactiveSeedingTimeLimitKey, BitTorrent::NO_SEEDING_TIME_LIMIT);
}

void PrivateOnly::setPublicInactiveSeedingTimeLimit(const int minutes)
{
    const int previous = publicInactiveSeedingTimeLimit();
    const int next = (minutes >= 0) ? minutes : BitTorrent::NO_SEEDING_TIME_LIMIT;
    if (previous == next)
        return;

    SettingsStorage::instance()->storeValue(PublicInactiveSeedingTimeLimitKey, next);
    if (auto *session = BitTorrent::Session::instance())
    {
        for (BitTorrent::Torrent *torrent : asConst(session->torrents()))
        {
            if (!isAllowed(torrent) && (torrentInactiveSeedingTimeLimit(torrent) == previous))
                setTorrentInactiveSeedingTimeLimit(torrent, next);
        }
    }
}

void PrivateOnly::stopPublicTorrents()
{
    if (auto *session = BitTorrent::Session::instance())
    {
        for (BitTorrent::Torrent *torrent : asConst(session->torrents()))
        {
            if (!isAllowed(torrent) && !torrent->isStopped())
                torrent->stop();
        }
    }
}

void PrivateOnly::install(QObject *context, std::function<void (const BitTorrent::Torrent *torrent)> onRemoved)
{
    auto *session = BitTorrent::Session::instance();
    if (!isBTMode())
        stopPublicTorrents();

    // The Web API applies the preferences at the end of a request, before the
    // session acts on them. A request that fails halfway never gets there, so
    // the statistics, updated every other second, catch what it left behind.
    QObject::connect(Preferences::instance(), &Preferences::changed, context, &enforceLockedSettings);
    QObject::connect(session, &BitTorrent::Session::statsUpdated, context, &enforceLockedSettings);

    QObject::connect(session, &BitTorrent::Session::torrentsLoaded, context
            , [](const QList<BitTorrent::Torrent *> &torrents)
    {
        if (isBTMode())
            return;
        for (BitTorrent::Torrent *torrent : torrents)
        {
            if (!isAllowed(torrent) && !torrent->isStopped())
                torrent->stop();
        }
    });

    QObject::connect(session, &BitTorrent::Session::restored, context, []
    {
        if (!isBTMode())
            stopPublicTorrents();
    });

    QObject::connect(session, &BitTorrent::Session::torrentStarted, context
            , [context, session](BitTorrent::Torrent *torrent)
    {
        if (isBTMode() || isAllowed(torrent))
            return;

        // TorrentImpl::start() emits torrentStarted before resuming in libtorrent.
        QMetaObject::invokeMethod(context, [session, torrentID = torrent->id()]
        {
            if (isBTMode())
                return;
            if (BitTorrent::Torrent *found = session->getTorrent(torrentID); found && !isAllowed(found) && !found->isStopped())
                found->stop();
        }, Qt::QueuedConnection);
    });

    QObject::connect(session, &BitTorrent::Session::torrentAdded, context
            , [context, session, onRemoved = std::move(onRemoved)](BitTorrent::Torrent *torrent)
    {
        if (isBTMode())
        {
            if (!isAllowed(torrent))
                applyPublicLimitsToNewTorrent(torrent);
            return;
        }

        if (isAllowed(torrent))
            return;

        LogMsg(u"Removed \"%1\": Quiltbit only adds private torrents."_s.arg(torrent->name()), Log::WARNING);
        onRemoved(torrent);
        // Not while the session is still telling others about the torrent.
        QMetaObject::invokeMethod(context, [session, torrentID = torrent->id()]
        {
            session->removeTorrent(torrentID, BitTorrent::TorrentRemoveOption::KeepContent);
        }, Qt::QueuedConnection);
    });

    QObject::connect(session, &BitTorrent::Session::torrentMetadataReceived, context
            , [](BitTorrent::Torrent *torrent)
    {
        if (isBTMode() && torrent->isPrivate())
        {
            LogMsg(u"\"%1\" is a private torrent. Before its metadata arrived, the magnet link may have looked for peers through DHT; private trackers prefer .torrent files."_s.arg(torrent->name()), Log::WARNING);
            restorePrivateLimitsIfMatchingPublic(torrent);
        }
    });
}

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

#import "qbtservicehub.h"

#include <libproc.h>
#include <sys/stat.h>
#include <unistd.h>

#include <QCoreApplication>

#include "base/bittorrent/sessionimpl.h"
#include "base/path.h"
#include "base/profile.h"
#include "base/settingsstorage.h"
#include "bridgeutils.h"
#include "qbtentry.h"

#import "qbtcoreserver.h"
#import "qbtremote.h"

@implementation QBTServiceState

- (instancetype)initWithWaitingForDrive:(NSArray<NSString *> *)waitingForDrive
                        waitingForSpace:(NSArray<NSString *> *)waitingForSpace
                                  moves:(NSDictionary<NSString *, NSArray<NSNumber *> *> *)moves
                             spaceNeeds:(NSDictionary<NSString *, NSNumber *> *)spaceNeeds
                    storageNeedsRestart:(BOOL)storageNeedsRestart
{
    if ((self = [super init]))
    {
        _waitingForDrive = [waitingForDrive copy];
        _waitingForSpace = [waitingForSpace copy];
        _moves = [moves copy];
        _spaceNeeds = [spaceNeeds copy];
        _storageNeedsRestart = storageNeedsRestart;
    }
    return self;
}

// Made empty by the wire's key-value decoding.
- (instancetype)init
{
    return [self initWithWaitingForDrive:@[] waitingForSpace:@[] moves:@{} spaceNeeds:@{}
                     storageNeedsRestart:NO];
}

@end

namespace
{
    QBTServiceState *(^g_stateProvider)(void);
    void (^g_recheckSpaceHandler)(void);
    void (^g_storageRefreshHandler)(void);
    NSData *(^g_trackerHistoryProvider)(void);
    void (^g_willQuitHandler)(void);
    void (^g_saveHandler)(void);
    void (^g_onChange)(void);
    void (^g_onDesktopEvent)(QBTDesktopEvent *);
}

@implementation QBTServiceHub

+ (QBTServiceState *(^)(void))stateProvider { return g_stateProvider; }
+ (void)setStateProvider:(QBTServiceState *(^)(void))block { g_stateProvider = [block copy]; }
+ (void (^)(void))recheckSpaceHandler { return g_recheckSpaceHandler; }
+ (void)setRecheckSpaceHandler:(void (^)(void))block { g_recheckSpaceHandler = [block copy]; }
+ (void (^)(void))storageRefreshHandler { return g_storageRefreshHandler; }
+ (void)setStorageRefreshHandler:(void (^)(void))block { g_storageRefreshHandler = [block copy]; }
+ (NSData *(^)(void))trackerHistoryProvider { return g_trackerHistoryProvider; }
+ (void)setTrackerHistoryProvider:(NSData *(^)(void))block { g_trackerHistoryProvider = [block copy]; }
+ (void (^)(void))willQuitHandler { return g_willQuitHandler; }

+ (void)setWillQuitHandler:(void (^)(void))block
{
    static const bool isConnected = []
    {
        QObject::connect(qApp, &QCoreApplication::aboutToQuit, qApp, []
        {
            if (g_willQuitHandler)
                g_willQuitHandler();
        });
        return true;
    }();
    (void)isConnected;
    g_willQuitHandler = [block copy];
}

+ (void (^)(void))saveHandler { return g_saveHandler; }
+ (void)setSaveHandler:(void (^)(void))block { g_saveHandler = [block copy]; }

+ (NSString *)configFolderPath
{
    return BridgeUtils::toNS(specialFolderLocation(SpecialFolder::Config).toString());
}

+ (NSString *)dataFolderPath
{
    return BridgeUtils::toNS(specialFolderLocation(SpecialFolder::Data).toString());
}

+ (void (^)(void))onChange { return g_onChange; }
+ (void)setOnChange:(void (^)(void))block { g_onChange = [block copy]; }
+ (void (^)(QBTDesktopEvent *))onDesktopEvent { return g_onDesktopEvent; }
+ (void)setOnDesktopEvent:(void (^)(QBTDesktopEvent *))block { g_onDesktopEvent = [block copy]; }

+ (QBTServiceState *)state
{
    return g_stateProvider ? g_stateProvider() : [[QBTServiceState alloc] init];
}

+ (void)recheckSpace
{
    if (g_recheckSpaceHandler)
        g_recheckSpaceHandler();
}

+ (void)refreshStorage
{
    if (g_storageRefreshHandler)
        g_storageRefreshHandler();
}

+ (NSData *)trackerHistory
{
    return g_trackerHistoryProvider ? g_trackerHistoryProvider() : [NSData data];
}

+ (int)coreProcessID
{
    return getpid();
}

+ (NSString *)coreBuildID
{
    // Read once: the file may be replaced while the core runs.
    static NSString *buildID = []
    {
        // This process's own file, QuiltbitCore, not the bundle's executable.
        char path[PROC_PIDPATHINFO_MAXSIZE] = {};
        if (proc_pidpath(getpid(), path, sizeof(path)) <= 0)
            return @"";
        return [QBTServiceHub buildIDOfExecutableAtPath:@(path)];
    }();
    return buildID;
}

+ (NSArray<NSString *> *)coreProfileArguments
{
    NSArray<NSString *> *arguments = NSProcessInfo.processInfo.arguments;
    return [QBTRemote profileArgumentsIn:[arguments subarrayWithRange:NSMakeRange(1, arguments.count - 1)]];
}

+ (NSString *)buildIDOfExecutableAtPath:(NSString *)path
{
    struct stat info {};
    if (stat(path.fileSystemRepresentation, &info) != 0)
        return @"";
    return [NSString stringWithFormat:@"%llu:%ld.%09ld", static_cast<unsigned long long>(info.st_ino),
        static_cast<long>(info.st_mtimespec.tv_sec), info.st_mtimespec.tv_nsec];
}

+ (void)shutDownCore
{
    [QBTCoreServer sayGoodbye];
    // After the reply has gone out.
    dispatch_async(dispatch_get_main_queue(), ^
    {
        qbt_macos_request_exit();
    });
}

+ (void)saveProfileWithCompletion:(void (^)(NSString *))completion
{
    void (^callback)(NSString *) = [completion copy];
    auto *session = dynamic_cast<BitTorrent::SessionImpl *>(BitTorrent::Session::instance());
    if (!session)
    {
        callback(@"resumeData");
        return;
    }
    session->saveResumeDataNow([callback](const bool saved)
    {
        // False also when nothing changed; a failed write is retried by the storage itself.
        SettingsStorage::instance()->save();
        if (g_saveHandler)
            g_saveHandler();
        callback(saved ? nil : @"resumeData");
    });
}

+ (void)notifyChange
{
    if (g_onChange)
        g_onChange();
}

+ (BOOL)forwardDesktopEvent:(QBTDesktopEvent *)event
{
    if (!g_onDesktopEvent)
        return NO;
    g_onDesktopEvent(event);
    return YES;
}

+ (void)appDisconnected
{
    g_onChange = nil;
    g_onDesktopEvent = nil;
}

@end

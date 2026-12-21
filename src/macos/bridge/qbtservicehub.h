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

// Where the background services, written in Swift and running beside the
// core, meet the bridge: they publish their state here and take requests,
// and the app reaches them here, in its own process or through the
// connection to the background core.

#pragma once

#import <Foundation/Foundation.h>

#include "qbtdesktop.h"

NS_ASSUME_NONNULL_BEGIN

// What the services know that the app shows. Immutable.
NS_SWIFT_SENDABLE
@interface QBTServiceState : NSObject
- (instancetype)initWithWaitingForDrive:(NSArray<NSString *> *)waitingForDrive
                        waitingForSpace:(NSArray<NSString *> *)waitingForSpace
                                  moves:(NSDictionary<NSString *, NSArray<NSNumber *> *> *)moves
                             spaceNeeds:(NSDictionary<NSString *, NSNumber *> *)spaceNeeds
                    storageNeedsRestart:(BOOL)storageNeedsRestart;
// Torrent IDs.
@property (nonatomic, readonly, copy) NSArray<NSString *> *waitingForDrive;
@property (nonatomic, readonly, copy) NSArray<NSString *> *waitingForSpace;
// By torrent ID: position in the queue (0 when moving), then, while moving
// and once measured, bytes done, bytes in all and bytes per second.
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSArray<NSNumber *> *> *moves;
// By volume URL: what the downloads on it still have to write.
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSNumber *> *spaceNeeds;
@property (nonatomic, readonly) BOOL storageNeedsRestart;
@end

@interface QBTServiceHub : NSObject

// Set by the services, in the process that hosts the core.
@property (class, nonatomic, copy, nullable) QBTServiceState *(^stateProvider)(void);
@property (class, nonatomic, copy, nullable) void (^recheckSpaceHandler)(void);
@property (class, nonatomic, copy, nullable) void (^storageRefreshHandler)(void);
@property (class, nonatomic, copy, nullable) NSData *(^trackerHistoryProvider)(void);
// Called as the core shuts down, after the session saved its torrents.
@property (class, nonatomic, copy, nullable) void (^willQuitHandler)(void);
// Called by saveProfile, for the services to write their files.
@property (class, nonatomic, copy, nullable) void (^saveHandler)(void);
// The profile's folders for settings and for the core's data, where the
// services also keep files.
@property (class, nonatomic, readonly, copy) NSString *configFolderPath;
@property (class, nonatomic, readonly, copy) NSString *dataFolderPath;

// Called by the app.
@property (class, nonatomic, readonly) QBTServiceState *state;
+ (void)recheckSpace;
+ (void)refreshStorage;
// What uploaded and downloaded by tracker over time, as JSON; empty when
// nothing records it.
@property (class, nonatomic, readonly, copy) NSData *trackerHistory;
// The core's process and the executable file it started from, as
// "<inode>:<modification time>", to tell whether the app was replaced since.
@property (class, nonatomic, readonly) int coreProcessID;
@property (class, nonatomic, readonly, copy) NSString *coreBuildID;
// The options the core was started with that pick its profile.
@property (class, nonatomic, readonly, copy) NSArray<NSString *> *coreProfileArguments;
// Shuts the core down, as quitting did before it ran in the background.
+ (void)shutDownCore;
// Writes the torrents' resume data, the settings and the services' files now,
// then calls back with nil, or with "resumeData" when some torrents' resume
// data did not come in time.
+ (void)saveProfileWithCompletion:(void (^)(NSString *_Nullable failure))completion;

// The app's listeners: told when the session or the services changed, and
// of each desktop event, which the core otherwise posts itself.
@property (class, nonatomic, copy, nullable) void (^onChange)(void);
@property (class, nonatomic, copy, nullable) void (^onDesktopEvent)(QBTDesktopEvent *event);

// For the process that hosts the core.
+ (void)notifyChange;
// Whether an app took the event.
+ (BOOL)forwardDesktopEvent:(QBTDesktopEvent *)event;
+ (void)appDisconnected;
// "<inode>:<modification time>" of the executable at `path`, or empty.
+ (NSString *)buildIDOfExecutableAtPath:(NSString *)path;

@end

NS_ASSUME_NONNULL_END

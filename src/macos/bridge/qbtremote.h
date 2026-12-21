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

// The app's side of the connection to the background core. Once connected,
// every call to the bridge's classes that reach into the core goes to the
// background core instead of this process, unchanged for the caller: the
// app then never starts a core of its own.

#pragma once

#import <Foundation/Foundation.h>

@class QBTTorrent;

NS_ASSUME_NONNULL_BEGIN

@interface QBTRemote : NSObject

// Whether the bridge's calls go to a background core.
@property (class, nonatomic, readonly) BOOL isActive;

// The running core's endpoint, as QuiltbitBroker holds it, and its process
// ID; nil when no core runs, or when the broker doesn't answer in time.
+ (nullable NSXPCListenerEndpoint *)coreEndpointWithTimeout:(NSTimeInterval)timeout processID:(nullable pid_t *)processID;

// The build of the core at the endpoint, as QBTServiceHub.coreBuildID gives
// it, without connecting the bridge; nil when it doesn't answer.
+ (nullable NSString *)buildIDOfCoreAtEndpoint:(NSXPCListenerEndpoint *)endpoint;

// The options that pick the profile, as QBTServiceHub.coreProfileArguments
// gives them for the core at the endpoint, without connecting the bridge;
// nil when it doesn't answer.
+ (nullable NSArray<NSString *> *)profileArgumentsOfCoreAtEndpoint:(NSXPCListenerEndpoint *)endpoint;

// Of command-line `arguments`, those that pick the profile, in order.
+ (NSArray<NSString *> *)profileArgumentsIn:(NSArray<NSString *> *)arguments;

// Asks the core at the endpoint to shut down, without connecting the bridge.
+ (void)shutDownCoreAtEndpoint:(NSXPCListenerEndpoint *)endpoint;

// Whether QuiltbitBroker answers, whether or not a core runs.
+ (BOOL)brokerAnswersWithTimeout:(NSTimeInterval)timeout;

// Connects to the core at the endpoint and sends the bridge's calls to it
// from then on. Called again after the core went away, with the new core's
// endpoint. Returns whether the core answered.
+ (BOOL)connectToEndpoint:(NSXPCListenerEndpoint *)endpoint;

// Reads the session's torrents from the core without blocking the calling
// thread, which the bridge's other calls do until the core answers. Calls
// back on the main thread with the list, or with nil when the core doesn't
// answer.
+ (void)fetchTorrents:(void (^)(NSArray<QBTTorrent *> *_Nullable torrents))completion;

// Called on the main thread when the connection to the core is lost.
@property (class, nonatomic, copy, nullable) void (^onDisconnect)(void);

@end

NS_ASSUME_NONNULL_END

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

// The XPC protocol of QuiltbitBroker, the launch agent through which the app
// finds the background core. The core is a child of the app, so that macOS
// shows the app as running in the background after it quits; a process that
// launchd did not start cannot publish a Mach service name, so the core hands
// its anonymous listener's endpoint to the broker, and the app asks the broker
// for it. Plain Objective-C, shared by the broker, the core and the app.

#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// The broker's Mach service, and the label of its launchd job, given the app's
// bundle identifier.
static inline NSString *QBTBrokerServiceName(NSString *bundleIdentifier)
{
    return [bundleIdentifier stringByAppendingString:@".broker"];
}

@protocol QBTBrokerProtocol

// Called by the core once it listens, with the arguments it was started
// with. The endpoint stays valid for as long as the core's connection to the
// broker lasts.
- (void)checkInCoreEndpoint:(NSXPCListenerEndpoint *)endpoint arguments:(NSArray<NSString *> *)arguments;

// Called by the core when it is asked to stop. A core that goes away
// without saying so crashed, and the broker starts it again.
- (void)coreWillExit;

// The running core's endpoint and process ID, or nil and 0 when none runs.
- (void)coreEndpointWithReply:(void (^)(NSXPCListenerEndpoint *_Nullable endpoint, pid_t processID))reply;

@end

NS_ASSUME_NONNULL_END

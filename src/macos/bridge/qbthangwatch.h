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

// Finds hangs of the app's main thread: a thread of its own asks the main
// thread for an answer every 0.25 s and, when none comes for 0.5 s, writes
// to ui-hangs.log what the user did last, whether the main thread waits for
// a call to the background core, and the main thread's call stack. The log
// is for finding what makes the pointer spin; it holds nothing but names of
// actions, file names and code.

#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface QBTHangWatch : NSObject

/// Starts watching, once, on the main thread; the log is
/// <folder>/ui-hangs.log, which is kept under 1 MB, with one older file.
+ (void)startWithLogFolder:(NSString *)folder;

/// Remembers what the user just did, for the log of a hang that follows.
+ (void)noteAction:(NSString *)action;

/// Writes a line to the log now, and remembers it as an action.
+ (void)logEvent:(NSString *)event;

/// For test builds: blocks the main thread as a call to the background
/// core does whose answer takes the given time.
+ (void)simulateCoreCallForSeconds:(double)seconds;

@end

#ifdef __cplusplus
extern "C" {
#endif

/// Around each call to the background core that waits for its answer.
void QBTHangWatchCoreCallBegan(const char *className, const char *selectorName);
void QBTHangWatchCoreCallEnded(void);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END

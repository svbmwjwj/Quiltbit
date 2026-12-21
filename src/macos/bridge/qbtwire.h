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

// How the bridge's calls and values cross between the app and the background
// core, which run the same executable: as property lists. Not for Swift.
//
// - Values: strings, numbers, data, dates, arrays and dictionaries as they
//   are; other objects of the bridge's snapshot classes as their class name
//   and properties, read and written with key-value coding.
// - References: objects that hold state in the core (the session, an
//   add-torrent request) as a handle the core keeps.
// - Callbacks: a block as a token; the core calls the app back with it.

#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// What one side does with references and callbacks.
@protocol QBTWireSide <NSObject>
- (NSString *)handleForReference:(id)object;
- (nullable id)referenceForHandle:(NSString *)handle className:(NSString *)className;
- (id)encodeBlock:(id)block;
- (nullable id)decodeBlock:(NSDictionary *)token;
@end

// Whether objects of the class hold state in the core, rather than being
// values that can be copied.
BOOL QBTWireIsReferenceClass(Class cls);

id QBTWireEncode(id _Nullable object, id<QBTWireSide> side);
id _Nullable QBTWireDecode(id _Nullable plist, id<QBTWireSide> side);

NSData *QBTWireArchive(id plist);
id _Nullable QBTWireUnarchive(NSData *data);

// The number of arguments a block takes, from the signature the compiler
// stores in it.
NSUInteger QBTWireBlockArity(id block);

// The type of a method argument or result, without qualifiers such as const.
const char *QBTWireBareType(const char *type);

// Boxes the value at `buffer`, of the given type, and the reverse. Only the
// types the bridge uses: objects, BOOL, integers and floating point.
id _Nullable QBTWireBoxScalar(const char *type, const void *buffer);
BOOL QBTWireUnboxScalar(const char *type, id _Nullable box, void *buffer);

NS_ASSUME_NONNULL_END

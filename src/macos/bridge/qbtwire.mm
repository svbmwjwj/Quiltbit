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

#import "qbtwire.h"

#import <objc/runtime.h>

#include <cstring>

namespace
{
    NSString *const TypeKey = @"$t";

    NSArray<NSString *> *propertyNames(Class cls)
    {
        static NSMutableDictionary<NSString *, NSArray<NSString *> *> *cache = [NSMutableDictionary dictionary];
        NSString *className = NSStringFromClass(cls);
        @synchronized (cache)
        {
            if (NSArray<NSString *> *names = cache[className])
                return names;
        }

        NSMutableArray<NSString *> *names = [NSMutableArray array];
        for (Class current = cls; (current != nil) && (current != [NSObject class]); current = class_getSuperclass(current))
        {
            unsigned int count = 0;
            objc_property_t *properties = class_copyPropertyList(current, &count);
            for (unsigned int i = 0; i < count; ++i)
            {
                NSString *name = @(property_getName(properties[i]));
                // NSObject's own, which classes may redeclare.
                if ([name isEqualToString:@"hash"] || [name isEqualToString:@"superclass"]
                    || [name isEqualToString:@"description"] || [name isEqualToString:@"debugDescription"])
                {
                    continue;
                }
                // Blocks don't copy; the classes that have them are references.
                const char *type = property_copyAttributeValue(properties[i], "T");
                const bool isBlock = (type != nullptr) && (std::strcmp(type, "@?") == 0);
                free(const_cast<char *>(type));
                if (!isBlock && ![names containsObject:name])
                    [names addObject:name];
            }
            free(properties);
        }
        @synchronized (cache)
        {
            cache[className] = names;
        }
        return names;
    }

    // The block ABI, as far as the signature: see clang's Block-ABI-Apple.
    struct BlockDescriptor
    {
        unsigned long reserved;
        unsigned long size;
    };

    struct BlockLayout
    {
        void *isa;
        int flags;
        int reserved;
        void (*invoke)(void *, ...);
        BlockDescriptor *descriptor;
    };

    constexpr int BlockHasCopyDispose = (1 << 25);
    constexpr int BlockHasSignature = (1 << 30);
}

BOOL QBTWireIsReferenceClass(Class cls)
{
    for (NSString *name in @[@"QBTSession", @"QBTDesktopEvents", @"QBTAddTorrentRequest"])
    {
        Class reference = NSClassFromString(name);
        if ((reference != nil) && [cls isSubclassOfClass:reference])
            return YES;
    }
    return NO;
}

id QBTWireEncode(id object, id<QBTWireSide> side)
{
    if ((object == nil) || (object == [NSNull null]))
        return @{TypeKey: @"nil"};
    if ([object isKindOfClass:[NSString class]] || [object isKindOfClass:[NSNumber class]]
        || [object isKindOfClass:[NSData class]] || [object isKindOfClass:[NSDate class]])
    {
        return object;
    }
    if ([object isKindOfClass:[NSArray class]] || [object isKindOfClass:[NSSet class]])
    {
        NSMutableArray *items = [NSMutableArray array];
        for (id item in object)
            [items addObject:QBTWireEncode(item, side)];
        return @{TypeKey: ([object isKindOfClass:[NSSet class]] ? @"set" : @"array"), @"v": items};
    }
    if ([object isKindOfClass:[NSDictionary class]])
    {
        NSMutableDictionary *items = [NSMutableDictionary dictionary];
        [object enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *)
        {
            items[[key description]] = QBTWireEncode(value, side);
        }];
        return @{TypeKey: @"dict", @"v": items};
    }
    if ([object isKindOfClass:[NSURL class]])
        return @{TypeKey: @"url", @"v": [object absoluteString]};
    if ([object isKindOfClass:[NSError class]])
    {
        NSError *error = object;
        return @{TypeKey: @"error", @"domain": error.domain, @"code": @(error.code), @"message": error.localizedDescription};
    }
    if ([object isKindOfClass:NSClassFromString(@"NSBlock")])
        return [side encodeBlock:object];
    if (QBTWireIsReferenceClass([object class]))
        return @{TypeKey: @"ref", @"c": NSStringFromClass([object class]), @"h": [side handleForReference:object]};

    NSMutableDictionary *properties = [NSMutableDictionary dictionary];
    for (NSString *name in propertyNames([object class]))
    {
        @try
        {
            properties[name] = QBTWireEncode([object valueForKey:name], side);
        }
        @catch (NSException *exception)
        {
            NSLog(@"Quiltbit: can't read %@.%@: %@", [object class], name, exception.reason);
        }
    }
    return @{TypeKey: @"obj", @"c": NSStringFromClass([object class]), @"p": properties};
}

id QBTWireDecode(id plist, id<QBTWireSide> side)
{
    if (![plist isKindOfClass:[NSDictionary class]])
        return plist;

    NSDictionary *dict = plist;
    NSString *type = dict[TypeKey];
    if ([type isEqualToString:@"nil"])
        return nil;
    if ([type isEqualToString:@"array"] || [type isEqualToString:@"set"])
    {
        NSMutableArray *items = [NSMutableArray array];
        for (id item in dict[@"v"])
        {
            if (id value = QBTWireDecode(item, side))
                [items addObject:value];
        }
        return [type isEqualToString:@"set"] ? [NSSet setWithArray:items] : items;
    }
    if ([type isEqualToString:@"dict"])
    {
        NSMutableDictionary *items = [NSMutableDictionary dictionary];
        [dict[@"v"] enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *)
        {
            if (id decoded = QBTWireDecode(value, side))
                items[key] = decoded;
        }];
        return items;
    }
    if ([type isEqualToString:@"url"])
        return [NSURL URLWithString:dict[@"v"]];
    if ([type isEqualToString:@"error"])
    {
        return [NSError errorWithDomain:dict[@"domain"] code:[dict[@"code"] integerValue]
                               userInfo:@{NSLocalizedDescriptionKey: dict[@"message"]}];
    }
    if ([type isEqualToString:@"block"])
        return [side decodeBlock:dict];
    if ([type isEqualToString:@"ref"])
        return [side referenceForHandle:dict[@"h"] className:dict[@"c"]];
    if ([type isEqualToString:@"obj"])
    {
        Class cls = NSClassFromString(dict[@"c"]);
        if ((cls == nil) || QBTWireIsReferenceClass(cls))
            return nil;
        id object = [[cls alloc] init];
        NSDictionary *properties = dict[@"p"];
        for (NSString *name in properties)
        {
            @try
            {
                [object setValue:QBTWireDecode(properties[name], side) forKey:name];
            }
            @catch (NSException *exception)
            {
                NSLog(@"Quiltbit: can't set %@.%@: %@", cls, name, exception.reason);
            }
        }
        return object;
    }
    return plist;
}

NSData *QBTWireArchive(id plist)
{
    NSError *error = nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:plist format:NSPropertyListBinaryFormat_v1_0 options:0 error:&error];
    if (data == nil)
        NSLog(@"Quiltbit: can't archive a call: %@", error);
    return (data != nil) ? data : [NSData data];
}

id QBTWireUnarchive(NSData *data)
{
    if (data.length == 0)
        return nil;
    return [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:nil error:nil];
}

NSUInteger QBTWireBlockArity(id block)
{
    const auto *layout = (__bridge const BlockLayout *)block;
    if ((layout->flags & BlockHasSignature) == 0)
        return 0;

    const auto *cursor = reinterpret_cast<const unsigned char *>(layout->descriptor) + sizeof(BlockDescriptor);
    if ((layout->flags & BlockHasCopyDispose) != 0)
        cursor += 2 * sizeof(void *);
    const char *signature = *reinterpret_cast<const char *const *>(cursor);
    NSMethodSignature *methodSignature = [NSMethodSignature signatureWithObjCTypes:signature];
    // The first argument is the block itself.
    return (methodSignature.numberOfArguments > 0) ? (methodSignature.numberOfArguments - 1) : 0;
}

const char *QBTWireBareType(const char *type)
{
    while ((*type != '\0') && (std::strchr("rnNoORV", *type) != nullptr))
        ++type;
    return type;
}

id QBTWireBoxScalar(const char *type, const void *buffer)
{
    switch (*QBTWireBareType(type))
    {
    case 'c': return @(*static_cast<const signed char *>(buffer));
    case 'B': return @(*static_cast<const bool *>(buffer));
    case 'C': return @(*static_cast<const unsigned char *>(buffer));
    case 's': return @(*static_cast<const short *>(buffer));
    case 'S': return @(*static_cast<const unsigned short *>(buffer));
    case 'i': return @(*static_cast<const int *>(buffer));
    case 'I': return @(*static_cast<const unsigned int *>(buffer));
    case 'l': return @(*static_cast<const long *>(buffer));
    case 'L': return @(*static_cast<const unsigned long *>(buffer));
    case 'q': return @(*static_cast<const long long *>(buffer));
    case 'Q': return @(*static_cast<const unsigned long long *>(buffer));
    case 'f': return @(*static_cast<const float *>(buffer));
    case 'd': return @(*static_cast<const double *>(buffer));
    default: return nil;
    }
}

BOOL QBTWireUnboxScalar(const char *type, id box, void *buffer)
{
    NSNumber *number = [box isKindOfClass:[NSNumber class]] ? box : @0;
    switch (*QBTWireBareType(type))
    {
    case 'c': *static_cast<signed char *>(buffer) = number.charValue; return YES;
    case 'B': *static_cast<bool *>(buffer) = number.boolValue; return YES;
    case 'C': *static_cast<unsigned char *>(buffer) = number.unsignedCharValue; return YES;
    case 's': *static_cast<short *>(buffer) = number.shortValue; return YES;
    case 'S': *static_cast<unsigned short *>(buffer) = number.unsignedShortValue; return YES;
    case 'i': *static_cast<int *>(buffer) = number.intValue; return YES;
    case 'I': *static_cast<unsigned int *>(buffer) = number.unsignedIntValue; return YES;
    case 'l': *static_cast<long *>(buffer) = number.longValue; return YES;
    case 'L': *static_cast<unsigned long *>(buffer) = number.unsignedLongValue; return YES;
    case 'q': *static_cast<long long *>(buffer) = number.longLongValue; return YES;
    case 'Q': *static_cast<unsigned long long *>(buffer) = number.unsignedLongLongValue; return YES;
    case 'f': *static_cast<float *>(buffer) = number.floatValue; return YES;
    case 'd': *static_cast<double *>(buffer) = number.doubleValue; return YES;
    default: return NO;
    }
}

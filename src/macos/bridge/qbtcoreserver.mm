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

#import "qbtcoreserver.h"

#import <objc/runtime.h>

#include <vector>

#include <QCoreApplication>
#include <QMetaObject>
#include <QTimer>

#import "qbtbrokerprotocol.h"
#import "qbtcoreprotocol.h"
#import "qbtservicehub.h"
#import "qbtwire.h"

namespace
{
    // Objects the app holds handles to, for as long as the core runs: few,
    // and small (the session, add-torrent requests).
    NSMutableDictionary<NSString *, id> *g_references;
    NSMapTable<id, NSString *> *g_handles;
    NSUInteger g_nextHandle = 0;

    id orNull(id object)
    {
        return (object != nil) ? object : [NSNull null];
    }

    id QBTCoreReference(NSString *handle)
    {
        if ([handle hasPrefix:@"shared:"])
        {
            Class cls = NSClassFromString([handle substringFromIndex:7]);
            return [cls respondsToSelector:@selector(shared)] ? [cls performSelector:@selector(shared)] : nil;
        }
        return g_references[handle];
    }
}

// One app's connection.
@interface QBTCoreSession : NSObject <QBTCoreService, QBTWireSide>
- (instancetype)initWithConnection:(NSXPCConnection *)connection;
@end

@implementation QBTCoreSession
{
    __weak NSXPCConnection *_connection;
}

- (instancetype)initWithConnection:(NSXPCConnection *)connection
{
    if ((self = [super init]))
        _connection = connection;
    return self;
}

// MARK: QBTWireSide

- (NSString *)handleForReference:(id)object
{
    // Singletons keep their handle across restarts of the core, since the
    // app holds on to them.
    Class cls = [object class];
    if ([cls respondsToSelector:@selector(shared)] && ([cls performSelector:@selector(shared)] == object))
        return [@"shared:" stringByAppendingString:NSStringFromClass(cls)];
    if (NSString *handle = [g_handles objectForKey:object])
        return handle;
    NSString *handle = [NSString stringWithFormat:@"%lu", static_cast<unsigned long>(++g_nextHandle)];
    g_references[handle] = object;
    [g_handles setObject:handle forKey:object];
    return handle;
}

- (id)referenceForHandle:(NSString *)handle className:(NSString *)className
{
    return QBTCoreReference(handle);
}

- (id)encodeBlock:(id)block
{
    // The core hands no blocks to the app.
    return @{@"$t": @"nil"};
}

- (id)decodeBlock:(NSDictionary *)token
{
    NSString *identifier = token[@"id"];
    const NSUInteger arity = [token[@"n"] unsignedIntegerValue];
    __weak NSXPCConnection *weakConnection = _connection;
    __weak QBTCoreSession *weakSelf = self;
    // Arguments are objects in every callback the bridge has.
    const auto call = [weakConnection, weakSelf, identifier](NSArray *arguments)
    {
        QBTCoreSession *strongSelf = weakSelf;
        id<QBTCoreClient> client = [weakConnection remoteObjectProxy];
        if ((strongSelf == nil) || (client == nil))
            return;
        NSMutableArray *encoded = [NSMutableArray array];
        for (id argument in arguments)
            [encoded addObject:QBTWireEncode((argument == [NSNull null]) ? nil : argument, strongSelf)];
        [client callBlock:identifier arguments:QBTWireArchive(encoded)];
    };
    switch (arity)
    {
    case 0:
        return [^{ call(@[]); } copy];
    case 1:
        return [^(id a) { call(@[orNull(a)]); } copy];
    case 2:
        return [^(id a, id b) { call(@[orNull(a), orNull(b)]); } copy];
    default:
        NSLog(@"Quiltbit core: callbacks with %lu arguments are not supported", static_cast<unsigned long>(arity));
        return nil;
    }
}

// MARK: QBTCoreService

- (void)invoke:(NSData *)callData reply:(void (^)(NSData *))reply
{
    // On Qt's main thread, which Qt's own loop wakes for at once.
    NSData *result = nil;
    QMetaObject::invokeMethod(qApp, [self, callData, &result]
    {
        @autoreleasepool
        {
            result = QBTWireArchive([self run:QBTWireUnarchive(callData)]);
        }
    }, Qt::BlockingQueuedConnection);
    reply(result);
}

- (NSDictionary *)failure:(NSString *)message
{
    NSLog(@"Quiltbit core: %@", message);
    return @{@"failed": message};
}

- (NSDictionary *)run:(NSDictionary *)call
{
    if (![call isKindOfClass:[NSDictionary class]])
        return [self failure:@"malformed call"];

    id target = nil;
    if (NSString *handle = call[@"h"])
        target = QBTCoreReference(handle);
    else
        target = NSClassFromString(call[@"c"]);
    const SEL selector = NSSelectorFromString(call[@"s"]);
    if ((target == nil) || ![target respondsToSelector:selector])
        return [self failure:[NSString stringWithFormat:@"no %@ for %@", call[@"s"], call[@"c"]]];

    NSMethodSignature *signature = [target methodSignatureForSelector:selector];
    NSArray *arguments = call[@"a"];
    if (arguments.count != (signature.numberOfArguments - 2))
        return [self failure:[NSString stringWithFormat:@"wrong argument count for %@", call[@"s"]]];

    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    invocation.target = target;
    invocation.selector = selector;

    // Kept alive until the call returns.
    NSMutableArray *objects = [NSMutableArray array];
    std::vector<__unsafe_unretained NSError *> errors(arguments.count, nil);
    std::vector<NSUInteger> errorIndexes;
    for (NSUInteger i = 0; i < arguments.count; ++i)
    {
        const char *type = QBTWireBareType([signature getArgumentTypeAtIndex:(i + 2)]);
        if (type[0] == '@')
        {
            id object = QBTWireDecode(arguments[i], self);
            if (object != nil)
                [objects addObject:object];
            __unsafe_unretained id value = object;
            [invocation setArgument:&value atIndex:(i + 2)];
        }
        else if ((type[0] == '^') && (type[1] == '@'))
        {
            __unsafe_unretained NSError **slot = &errors[i];
            [invocation setArgument:&slot atIndex:(i + 2)];
            errorIndexes.push_back(i);
        }
        else
        {
            NSUInteger size = 0;
            NSGetSizeAndAlignment(type, &size, nullptr);
            std::vector<unsigned char> buffer(size);
            if (!QBTWireUnboxScalar(type, arguments[i], buffer.data()))
                return [self failure:[NSString stringWithFormat:@"argument type %s of %@", type, call[@"s"]]];
            [invocation setArgument:buffer.data() atIndex:(i + 2)];
        }
    }

    [invocation invoke];

    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    const char *returnType = QBTWireBareType(signature.methodReturnType);
    if (returnType[0] == '@')
    {
        __unsafe_unretained id value = nil;
        [invocation getReturnValue:&value];
        result[@"r"] = QBTWireEncode(value, self);
    }
    else if (returnType[0] != 'v')
    {
        std::vector<unsigned char> buffer(signature.methodReturnLength);
        [invocation getReturnValue:buffer.data()];
        if (id box = QBTWireBoxScalar(returnType, buffer.data()))
            result[@"r"] = box;
    }
    NSMutableDictionary *outErrors = [NSMutableDictionary dictionary];
    for (const NSUInteger index : errorIndexes)
    {
        if (errors[index] != nil)
            outErrors[[NSString stringWithFormat:@"%lu", static_cast<unsigned long>(index)]] = QBTWireEncode(errors[index], self);
    }
    if (outErrors.count > 0)
        result[@"e"] = outErrors;
    return result;
}

@end

@interface QBTCoreServer () <NSXPCListenerDelegate>
@end

@implementation QBTCoreServer
{
    NSXPCListener *_listener;
    NSXPCConnection *_broker;
    // Apps connected now; a reopened app may connect before the old
    // connection is torn down.
    NSInteger _connectionCount;
    BOOL _hasSaidGoodbye;
}

+ (QBTCoreServer *)shared
{
    static QBTCoreServer *shared = [[QBTCoreServer alloc] init];
    return shared;
}

+ (void)start
{
    g_references = [NSMutableDictionary dictionary];
    g_handles = [NSMapTable weakToStrongObjectsMapTable];
    // Read now, before the app can be replaced while the core runs.
    (void)QBTServiceHub.coreBuildID;

    // Qt's loop doesn't run the main run loop, which the services' timers
    // and notifications and the main dispatch queue need: it is run here,
    // a few times a second, for whatever is due.
    auto *runLoopPump = new QTimer(qApp);
    runLoopPump->setInterval(50);
    QObject::connect(runLoopPump, &QTimer::timeout, qApp, []
    {
        while (CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0, true) == kCFRunLoopRunHandledSource)
        {
        }
    });
    runLoopPump->start();

    [[self shared] listen];

    // Stopping from the Dock, from System Settings or by logging out sends
    // SIGTERM; qBittorrent's handler shuts down, which may take long enough
    // to be killed. Watched besides it, through kqueue, so that the broker
    // hears at once.
    static dispatch_source_t termination = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(termination, ^
    {
        [QBTCoreServer sayGoodbye];
    });
    dispatch_resume(termination);
    // Any other way out, such as the Web UI's shutdown.
    QObject::connect(qApp, &QCoreApplication::aboutToQuit, qApp, []
    {
        [QBTCoreServer sayGoodbye];
    });
}

+ (void)sayGoodbye
{
    QBTCoreServer *server = [self shared];
    if (server->_hasSaidGoodbye)
        return;
    server->_hasSaidGoodbye = YES;
    [[server->_broker remoteObjectProxy] coreWillExit];
}

- (void)listen
{
    _listener = [NSXPCListener anonymousListener];
    _listener.delegate = self;
    [_listener resume];
    [self checkIn];
}

- (void)checkIn
{
    NSString *bundleIdentifier = NSBundle.mainBundle.bundleIdentifier;
    if (bundleIdentifier == nil)
    {
        NSLog(@"Quiltbit core: not inside the app bundle, so no app can find it");
        return;
    }

    [_broker invalidate];
    _broker = [[NSXPCConnection alloc] initWithMachServiceName:QBTBrokerServiceName(bundleIdentifier) options:0];
    _broker.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(QBTBrokerProtocol)];
    __weak QBTCoreServer *weakSelf = self;
    _broker.interruptionHandler = ^
    {
        // The broker restarted, and forgot the endpoint.
        NSLog(@"Quiltbit core: broker interrupted, checking in again");
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^
        {
            [weakSelf checkIn];
        });
    };
    __weak NSXPCConnection *weakBroker = _broker;
    _broker.invalidationHandler = ^
    {
        // No broker: it is being registered again after an upgrade, or
        // background activity is off. Tried again a little later.
        dispatch_async(dispatch_get_main_queue(), ^
        {
            QBTCoreServer *strongSelf = weakSelf;
            if ((strongSelf == nil) || (strongSelf->_broker != weakBroker))
                return;
            NSLog(@"Quiltbit core: no broker to check in with; trying again in 5 seconds");
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^
            {
                [weakSelf checkIn];
            });
        });
    };
    [_broker resume];
    [[_broker remoteObjectProxyWithErrorHandler:^(NSError *error)
    {
        NSLog(@"Quiltbit core: can't reach the broker: %@", error);
    }] checkInCoreEndpoint:_listener.endpoint arguments:[NSProcessInfo.processInfo.arguments subarrayWithRange:NSMakeRange(1, NSProcessInfo.processInfo.arguments.count - 1)]];
}

- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)connection
{
    if (connection.effectiveUserIdentifier != getuid())
        return NO;

    QBTCoreSession *session = [[QBTCoreSession alloc] initWithConnection:connection];
    connection.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(QBTCoreService)];
    connection.exportedObject = session;
    connection.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(QBTCoreClient)];
    __weak QBTCoreServer *weakSelf = self;
    connection.invalidationHandler = ^
    {
        dispatch_async(dispatch_get_main_queue(), ^
        {
            [weakSelf connectionEnded];
        });
    };
    // Counted on the main queue, like the end of the connection.
    dispatch_async(dispatch_get_main_queue(), ^
    {
        if (QBTCoreServer *strongSelf = weakSelf)
            ++strongSelf->_connectionCount;
    });
    [connection resume];
    NSLog(@"Quiltbit core: app %d connected", connection.processIdentifier);
    return YES;
}

- (void)connectionEnded
{
    NSLog(@"Quiltbit core: app disconnected");
    if (--_connectionCount <= 0)
    {
        _connectionCount = 0;
        [QBTServiceHub appDisconnected];
    }
}

@end

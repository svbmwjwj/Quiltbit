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

#import "qbtremote.h"

#import <objc/message.h>
#import <objc/runtime.h>

#include <vector>

#import "qbtbrokerprotocol.h"
#import "qbtcoreprotocol.h"
#import "qbthangwatch.h"
#import "qbtwire.h"

namespace
{
    // The classes whose methods reach into the core. The others are values
    // and stay local.
    NSArray<NSString *> *forwardedClassNames()
    {
        return @[@"QBTSession", @"QBTLegalNotice", @"QBTTorrentInspector", @"QBTSpeedLimits", @"QBTMoveQueue",
            @"QBTSettings", @"QBTSkippedFiles", @"QBTDownloadSettings", @"QBTAdvancedSettings", @"QBTBehaviorSettings",
            @"QBTBitTorrentSettings", @"QBTConnectionSettings", @"QBTSpeedSettings", @"QBTWebUISettings",
            @"QBTAddTorrentDefaults", @"QBTAddTorrentRequest", @"QBTTorrentOptions", @"QBTDesktopEvents",
            @"QBTDesktopSettings", @"QBTCoreFeatures", @"QBTServiceHub"];
    }

    const char HandleKey = 0;

    BOOL g_isActive = NO;
    NSXPCConnection *g_connection;
    void (^g_onDisconnect)(void);
    BOOL g_isDisconnectReported = NO;
}

// The app's half of the wire: proxies for the core's objects, and the blocks
// handed to the core.
@interface QBTRemoteSide : NSObject <QBTWireSide, QBTCoreClient>
@property (nonatomic, copy, nullable) NSString *currentSelector;
@end

@implementation QBTRemoteSide
{
    NSMutableDictionary<NSString *, id> *_proxies;
    NSMutableDictionary<NSString *, id> *_blocks;
    NSMutableSet<NSString *> *_oneShotBlocks;
}

+ (QBTRemoteSide *)shared
{
    static QBTRemoteSide *shared = [[QBTRemoteSide alloc] init];
    return shared;
}

- (instancetype)init
{
    if ((self = [super init]))
    {
        _proxies = [NSMutableDictionary dictionary];
        _blocks = [NSMutableDictionary dictionary];
        _oneShotBlocks = [NSMutableSet set];
    }
    return self;
}

- (NSString *)handleForReference:(id)object
{
    NSString *handle = objc_getAssociatedObject(object, &HandleKey);
    return (handle != nil) ? handle : @"";
}

- (id)referenceForHandle:(NSString *)handle className:(NSString *)className
{
    if (id proxy = _proxies[handle])
        return proxy;
    Class cls = NSClassFromString(className);
    if (cls == nil)
        return nil;
    // Never initialized: every method it has goes to the core. Kept for good,
    // so that its own deallocation never runs on the empty object.
    id proxy = class_createInstance(cls, 0);
    objc_setAssociatedObject(proxy, &HandleKey, handle, OBJC_ASSOCIATION_COPY);
    _proxies[handle] = proxy;
    return proxy;
}

- (id)encodeBlock:(id)block
{
    NSString *token = NSUUID.UUID.UUIDString;
    _blocks[token] = [block copy];
    // A block given to a setter stays; one given to a method is called once.
    if (![self.currentSelector hasPrefix:@"set"])
        [_oneShotBlocks addObject:token];
    return @{@"$t": @"block", @"id": token, @"n": @(QBTWireBlockArity(block))};
}

- (id)decodeBlock:(NSDictionary *)token
{
    return nil;
}

- (void)callBlock:(NSString *)token arguments:(NSData *)argumentData
{
    dispatch_async(dispatch_get_main_queue(), ^
    {
        id block = self->_blocks[token];
        if (block == nil)
            return;
        if ([self->_oneShotBlocks containsObject:token])
        {
            [self->_blocks removeObjectForKey:token];
            [self->_oneShotBlocks removeObject:token];
        }
        NSArray *encoded = QBTWireUnarchive(argumentData);
        std::vector<id> arguments;
        for (id item in encoded)
            arguments.push_back(QBTWireDecode(item, self));
        switch (arguments.size())
        {
        case 0:
            ((void (^)(void))block)();
            break;
        case 1:
            ((void (^)(id))block)(arguments[0]);
            break;
        case 2:
            ((void (^)(id, id))block)(arguments[0], arguments[1]);
            break;
        default:
            break;
        }
    });
}

// Drops the blocks and proxies of a core that went away.
- (void)reset
{
    [_blocks removeAllObjects];
    [_oneShotBlocks removeAllObjects];
    for (NSString *handle in _proxies.allKeys)
    {
        // The singletons' handles stay valid with the next core.
        if (![handle hasPrefix:@"shared:"])
            [_proxies removeObjectForKey:handle];
    }
}

@end

namespace
{
    void reportDisconnect()
    {
        dispatch_async(dispatch_get_main_queue(), ^
        {
            if (g_isDisconnectReported)
                return;
            g_isDisconnectReported = YES;
            NSLog(@"Quiltbit: lost the connection to the background core");
            if (g_onDisconnect)
                g_onDisconnect();
        });
    }

    // Replaces each method by a call to the core.
    void forwardInvocation(id self, SEL, NSInvocation *invocation)
    {
        QBTRemoteSide *side = [QBTRemoteSide shared];
        const BOOL isClass = object_isClass(self);
        NSMethodSignature *signature = invocation.methodSignature;
        NSString *selectorName = NSStringFromSelector(invocation.selector);

        NSMutableDictionary *call = [NSMutableDictionary dictionary];
        call[@"c"] = NSStringFromClass(isClass ? (Class)self : [self class]);
        call[@"s"] = selectorName;
        if (!isClass)
            call[@"h"] = [side handleForReference:self];

        side.currentSelector = selectorName;
        NSMutableArray *arguments = [NSMutableArray array];
        std::vector<NSUInteger> errorIndexes;
        for (NSUInteger i = 2; i < signature.numberOfArguments; ++i)
        {
            const char *type = QBTWireBareType([signature getArgumentTypeAtIndex:i]);
            if (type[0] == '@')
            {
                __unsafe_unretained id value = nil;
                [invocation getArgument:&value atIndex:i];
                [arguments addObject:QBTWireEncode(value, side)];
            }
            else if ((type[0] == '^') && (type[1] == '@'))
            {
                [arguments addObject:@{@"$t": @"nil"}];
                errorIndexes.push_back(i - 2);
            }
            else
            {
                NSUInteger size = 0;
                NSGetSizeAndAlignment(type, &size, nullptr);
                std::vector<unsigned char> buffer(size);
                [invocation getArgument:buffer.data() atIndex:i];
                id box = QBTWireBoxScalar(type, buffer.data());
                [arguments addObject:((box != nil) ? box : @0)];
            }
        }
        side.currentSelector = nil;
        call[@"a"] = arguments;

        __block NSData *resultData = nil;
        if (g_connection != nil)
        {
            id<QBTCoreService> core = [g_connection synchronousRemoteObjectProxyWithErrorHandler:^(NSError *error)
            {
                NSLog(@"Quiltbit: %@ failed: %@", selectorName, error);
            }];
            QBTHangWatchCoreCallBegan(class_getName(isClass ? (Class)self : [self class]), sel_getName(invocation.selector));
            [core invoke:QBTWireArchive(call) reply:^(NSData *data)
            {
                resultData = data;
            }];
            QBTHangWatchCoreCallEnded();
        }
        NSDictionary *result = (resultData != nil) ? QBTWireUnarchive(resultData) : nil;

        const char *returnType = QBTWireBareType(signature.methodReturnType);
        if (returnType[0] == '@')
        {
            id value = QBTWireDecode(result[@"r"], side);
            // Outlives this function, for the caller to retain.
            if (value != nil)
                CFAutorelease(CFBridgingRetain(value));
            __unsafe_unretained id unretained = value;
            [invocation setReturnValue:&unretained];
        }
        else if (returnType[0] != 'v')
        {
            std::vector<unsigned char> buffer(signature.methodReturnLength, 0);
            QBTWireUnboxScalar(returnType, result[@"r"], buffer.data());
            [invocation setReturnValue:buffer.data()];
        }

        NSDictionary *errors = result[@"e"];
        for (const NSUInteger index : errorIndexes)
        {
            NSError *__autoreleasing *pointer = nullptr;
            [invocation getArgument:&pointer atIndex:(index + 2)];
            if (pointer == nullptr)
                continue;
            id encoded = errors[[NSString stringWithFormat:@"%lu", static_cast<unsigned long>(index)]];
            *pointer = (encoded != nil) ? QBTWireDecode(encoded, side) : nil;
        }
    }

    void installForwarding(Class cls)
    {
        static NSSet<NSString *> *kept = [NSSet setWithArray:@[@"alloc", @"allocWithZone:", @"init", @"dealloc",
            @".cxx_destruct", @".cxx_construct", @"initialize", @"load", @"forwardInvocation:",
            @"methodSignatureForSelector:", @"respondsToSelector:", @"class", @"copyWithZone:"]];
        unsigned int count = 0;
        Method *methods = class_copyMethodList(cls, &count);
        for (unsigned int i = 0; i < count; ++i)
        {
            const SEL selector = method_getName(methods[i]);
            if ([kept containsObject:NSStringFromSelector(selector)])
                continue;
            class_replaceMethod(cls, selector, _objc_msgForward, method_getTypeEncoding(methods[i]));
        }
        free(methods);
        class_replaceMethod(cls, @selector(forwardInvocation:), reinterpret_cast<IMP>(forwardInvocation), "v@:@");
    }
}

@implementation QBTRemote

+ (BOOL)isActive
{
    return g_isActive;
}

+ (void (^)(void))onDisconnect
{
    return g_onDisconnect;
}

+ (void)setOnDisconnect:(void (^)(void))block
{
    g_onDisconnect = [block copy];
}

+ (void)fetchTorrents:(void (^)(NSArray<QBTTorrent *> *))completion
{
    void (^finish)(NSArray<QBTTorrent *> *) = ^(NSArray<QBTTorrent *> *torrents)
    {
        dispatch_async(dispatch_get_main_queue(), ^
        {
            completion(torrents);
        });
    };
    if (g_connection == nil)
    {
        finish(nil);
        return;
    }
    NSDictionary *call = @{@"c": @"QBTSession", @"s": @"torrents", @"h": @"shared:QBTSession", @"a": @[]};
    [[g_connection remoteObjectProxyWithErrorHandler:^(NSError *error)
    {
        NSLog(@"Quiltbit: torrents failed: %@", error);
        finish(nil);
    }] invoke:QBTWireArchive(call) reply:^(NSData *data)
    {
        // Off the main thread: the torrents are values, which never refer
        // back to this side.
        NSDictionary *result = QBTWireUnarchive(data);
        id torrents = QBTWireDecode(result[@"r"], [QBTRemoteSide shared]);
        finish([torrents isKindOfClass:[NSArray class]] ? torrents : nil);
    }];
}

+ (BOOL)brokerAnswersWithTimeout:(NSTimeInterval)timeout
{
    BOOL answered = NO;
    [self coreEndpointWithTimeout:timeout processID:nullptr answered:&answered];
    return answered;
}

+ (NSXPCListenerEndpoint *)coreEndpointWithTimeout:(NSTimeInterval)timeout processID:(pid_t *)processID
{
    return [self coreEndpointWithTimeout:timeout processID:processID answered:nullptr];
}

+ (NSXPCListenerEndpoint *)coreEndpointWithTimeout:(NSTimeInterval)timeout processID:(pid_t *)processID answered:(BOOL *)brokerAnswered
{
    NSString *bundleIdentifier = NSBundle.mainBundle.bundleIdentifier;
    if (bundleIdentifier == nil)
        return nil;

    NSXPCConnection *broker = [[NSXPCConnection alloc] initWithMachServiceName:QBTBrokerServiceName(bundleIdentifier) options:0];
    broker.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(QBTBrokerProtocol)];
    [broker resume];

    // Not the synchronous proxy: a broker that launchd refuses to start
    // would make it wait for ever.
    dispatch_semaphore_t answered = dispatch_semaphore_create(0);
    __block NSXPCListenerEndpoint *endpoint = nil;
    __block pid_t corePID = 0;
    __block BOOL didAnswer = NO;
    [[broker remoteObjectProxyWithErrorHandler:^(NSError *error)
    {
        NSLog(@"Quiltbit: can't reach the broker: %@", error);
        dispatch_semaphore_signal(answered);
    }] coreEndpointWithReply:^(NSXPCListenerEndpoint *reply, pid_t pid)
    {
        endpoint = reply;
        corePID = pid;
        didAnswer = YES;
        dispatch_semaphore_signal(answered);
    }];
    const long timedOut = dispatch_semaphore_wait(answered, dispatch_time(DISPATCH_TIME_NOW, static_cast<int64_t>(timeout * NSEC_PER_SEC)));
    [broker invalidate];
    if (brokerAnswered != nullptr)
        *brokerAnswered = (timedOut == 0) && didAnswer;
    if (timedOut != 0)
    {
        NSLog(@"Quiltbit: the broker didn't answer");
        return nil;
    }
    if (processID != nullptr)
        *processID = corePID;
    return endpoint;
}

// One call to the hub of the core at the endpoint, on a connection of its
// own; nil when the core doesn't answer within 10 seconds.
+ (nullable NSDictionary *)callHubAtEndpoint:(NSXPCListenerEndpoint *)endpoint selector:(NSString *)selector
{
    NSXPCConnection *connection = [[NSXPCConnection alloc] initWithListenerEndpoint:endpoint];
    connection.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(QBTCoreService)];
    [connection resume];
    dispatch_semaphore_t answered = dispatch_semaphore_create(0);
    __block NSDictionary *result = nil;
    NSDictionary *call = @{@"c": @"QBTServiceHub", @"s": selector, @"a": @[]};
    [[connection remoteObjectProxyWithErrorHandler:^(NSError *)
    {
        dispatch_semaphore_signal(answered);
    }] invoke:QBTWireArchive(call) reply:^(NSData *data)
    {
        result = QBTWireUnarchive(data);
        dispatch_semaphore_signal(answered);
    }];
    const long timedOut = dispatch_semaphore_wait(answered, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC));
    [connection invalidate];
    return (timedOut == 0) ? result : nil;
}

+ (NSString *)buildIDOfCoreAtEndpoint:(NSXPCListenerEndpoint *)endpoint
{
    id buildID = [self callHubAtEndpoint:endpoint selector:@"coreBuildID"][@"r"];
    return [buildID isKindOfClass:[NSString class]] ? buildID : nil;
}

+ (NSArray<NSString *> *)profileArgumentsOfCoreAtEndpoint:(NSXPCListenerEndpoint *)endpoint
{
    // Arrays come back in the wire's encoding.
    id arguments = QBTWireDecode([self callHubAtEndpoint:endpoint selector:@"coreProfileArguments"][@"r"], [QBTRemoteSide shared]);
    return [arguments isKindOfClass:[NSArray class]] ? arguments : nil;
}

+ (NSArray<NSString *> *)profileArgumentsIn:(NSArray<NSString *> *)arguments
{
    NSPredicate *picksProfile = [NSPredicate predicateWithBlock:^BOOL(NSString *argument, NSDictionary *)
    {
        return [argument hasPrefix:@"--profile"] || [argument hasPrefix:@"--configuration"]
            || [argument isEqualToString:@"--relative-fastresume"];
    }];
    return [arguments filteredArrayUsingPredicate:picksProfile];
}

+ (void)shutDownCoreAtEndpoint:(NSXPCListenerEndpoint *)endpoint
{
    [self callHubAtEndpoint:endpoint selector:@"shutDownCore"];
}

+ (BOOL)connectToEndpoint:(NSXPCListenerEndpoint *)endpoint
{
    [g_connection invalidate];
    [[QBTRemoteSide shared] reset];

    NSXPCConnection *connection = [[NSXPCConnection alloc] initWithListenerEndpoint:endpoint];
    connection.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(QBTCoreService)];
    connection.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(QBTCoreClient)];
    connection.exportedObject = [QBTRemoteSide shared];
    __weak NSXPCConnection *weakConnection = connection;
    const auto lost = ^
    {
        // Only for the current connection, not one replaced since.
        dispatch_async(dispatch_get_main_queue(), ^
        {
            if ((weakConnection != nil) && (weakConnection == g_connection))
                reportDisconnect();
        });
    };
    connection.interruptionHandler = lost;
    connection.invalidationHandler = lost;
    [connection resume];

    // Checks that it answers before switching to it.
    dispatch_semaphore_t answered = dispatch_semaphore_create(0);
    __block BOOL isAlive = NO;
    NSDictionary *ping = @{@"c": @"QBTServiceHub", @"s": @"coreProcessID", @"a": @[]};
    [[connection remoteObjectProxyWithErrorHandler:^(NSError *)
    {
        dispatch_semaphore_signal(answered);
    }] invoke:QBTWireArchive(ping) reply:^(NSData *data)
    {
        isAlive = [QBTWireUnarchive(data)[@"r"] intValue] > 0;
        dispatch_semaphore_signal(answered);
    }];
    if ((dispatch_semaphore_wait(answered, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) != 0) || !isAlive)
    {
        [connection invalidate];
        return NO;
    }

    g_connection = connection;
    g_isDisconnectReported = NO;
    if (!g_isActive)
    {
        for (NSString *name in forwardedClassNames())
        {
            Class cls = NSClassFromString(name);
            if (cls == nil)
                continue;
            installForwarding(cls);
            installForwarding(object_getClass(cls));
        }
        g_isActive = YES;
    }
    return YES;
}

@end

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

// QuiltbitBroker: a launch agent, registered by the app with SMAppService, that
// keeps the background core's XPC endpoint for the app to find.

#import <Foundation/Foundation.h>

#include <spawn.h>
#include <sys/wait.h>

#include <vector>

#import "qbtbrokerprotocol.h"

extern char **environ;

@interface QBTBroker : NSObject <QBTBrokerProtocol, NSXPCListenerDelegate>
@end

@implementation QBTBroker
{
    NSXPCListenerEndpoint *_coreEndpoint;
    NSXPCConnection *_coreConnection;
    NSArray<NSString *> *_coreArguments;
    BOOL _isCoreExiting;
    NSMutableArray<NSDate *> *_restarts;
}

- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)connection
{
    // Only processes of the same user reach a launch agent's Mach service.
    if (connection.effectiveUserIdentifier != getuid())
        return NO;

    connection.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(QBTBrokerProtocol)];
    connection.exportedObject = self;
    __weak QBTBroker *weakSelf = self;
    __weak NSXPCConnection *weakConnection = connection;
    connection.invalidationHandler = ^{
        // Called on the connection's queue; the state lives on the main queue.
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf connectionEnded:weakConnection];
        });
    };
    connection.interruptionHandler = connection.invalidationHandler;
    [connection resume];
    return YES;
}

- (void)connectionEnded:(NSXPCConnection *)connection
{
    if ((connection == nil) || (connection != _coreConnection))
        return;

    NSLog(@"QuiltbitBroker: core %d went away", connection.processIdentifier);
    _coreConnection = nil;
    _coreEndpoint = nil;
    if (_isCoreExiting)
        return;
    // An open app starts a new core at once, as its own child, which keeps
    // the Dock showing the app as running in the background after it quits.
    // Without one, after a while, the broker does.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (_coreConnection == nil)
            [self restartCore];
    });
}

// Starts the core again after a crash, as a child of the broker. Gives up
// after three crashes in ten minutes.
- (void)restartCore
{
    if (_restarts == nil)
        _restarts = [NSMutableArray array];
    [_restarts filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDate *date, NSDictionary *)
    {
        return date.timeIntervalSinceNow > -600;
    }]];
    if (_restarts.count >= 3)
    {
        NSLog(@"QuiltbitBroker: the core keeps crashing; not starting it again");
        return;
    }
    [_restarts addObject:[NSDate date]];

    NSString *core = [NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"QuiltbitCore"];
    NSMutableArray<NSString *> *arguments = [NSMutableArray arrayWithObject:core];
    [arguments addObjectsFromArray:(_coreArguments != nil) ? _coreArguments : @[]];
    std::vector<char *> argv;
    for (NSString *argument in arguments)
        argv.push_back(strdup(argument.fileSystemRepresentation));
    argv.push_back(nullptr);

    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    for (int descriptor = 0; descriptor <= 2; ++descriptor)
        posix_spawn_file_actions_addopen(&actions, descriptor, "/dev/null", ((descriptor == 0) ? O_RDONLY : O_WRONLY), 0);
    posix_spawnattr_t attributes;
    posix_spawnattr_init(&attributes);
    // dispatch_main() blocks every signal on this thread, and the mask would
    // carry over: the core could then not be stopped from the Dock, by
    // logging out, or by the app.
    sigset_t noSignals;
    sigset_t allSignals;
    sigemptyset(&noSignals);
    sigfillset(&allSignals);
    posix_spawnattr_setsigmask(&attributes, &noSignals);
    posix_spawnattr_setsigdefault(&attributes, &allSignals);
    posix_spawnattr_setflags(&attributes, POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF);
    pid_t pid = 0;
    const int result = posix_spawn(&pid, core.fileSystemRepresentation, &actions, &attributes, argv.data(), environ);
    posix_spawnattr_destroy(&attributes);
    posix_spawn_file_actions_destroy(&actions);
    for (char *argument : argv)
        free(argument);
    if (result == 0)
    {
        NSLog(@"QuiltbitBroker: core crashed; started it again as %d", pid);
        // Reaped when it ends, so that it leaves no zombie behind.
        dispatch_source_t exit = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, static_cast<uintptr_t>(pid), DISPATCH_PROC_EXIT, dispatch_get_main_queue());
        dispatch_source_set_event_handler(exit, ^{
            int status = 0;
            waitpid(pid, &status, WNOHANG);
            dispatch_source_cancel(exit);
        });
        dispatch_resume(exit);
    }
    else
        NSLog(@"QuiltbitBroker: can't start the core: %s", strerror(result));
}

- (void)checkInCoreEndpoint:(NSXPCListenerEndpoint *)endpoint arguments:(NSArray<NSString *> *)arguments
{
    NSXPCConnection *connection = NSXPCConnection.currentConnection;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSLog(@"QuiltbitBroker: core %d checked in", connection.processIdentifier);
        _coreConnection = connection;
        _coreEndpoint = endpoint;
        _coreArguments = [arguments copy];
        _isCoreExiting = NO;
    });
}

- (void)coreWillExit
{
    NSXPCConnection *connection = NSXPCConnection.currentConnection;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (connection == _coreConnection)
            _isCoreExiting = YES;
    });
}

- (void)coreEndpointWithReply:(void (^)(NSXPCListenerEndpoint *, pid_t))reply
{
    dispatch_async(dispatch_get_main_queue(), ^{
        reply(_coreEndpoint, (_coreConnection != nil) ? _coreConnection.processIdentifier : 0);
    });
}

@end

int main()
{
    @autoreleasepool
    {
        NSString *bundleIdentifier = NSBundle.mainBundle.bundleIdentifier;
        if (bundleIdentifier == nil)
        {
            NSLog(@"QuiltbitBroker: must run from inside the app bundle");
            return EXIT_FAILURE;
        }

        QBTBroker *broker = [QBTBroker new];
        NSXPCListener *listener = [[NSXPCListener alloc] initWithMachServiceName:QBTBrokerServiceName(bundleIdentifier)];
        listener.delegate = broker;
        [listener resume];
        dispatch_main();
    }
}

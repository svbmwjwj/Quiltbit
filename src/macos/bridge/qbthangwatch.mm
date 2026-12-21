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

#import "qbthangwatch.h"

#import <AppKit/AppKit.h>

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstring>
#include <pthread.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#import "qbtmainthreadstack.h"
#import "qbtremote.h"

namespace
{
    constexpr uint64_t Second = 1'000'000'000;
    // How often the main thread is asked for an answer.
    constexpr useconds_t PingInterval = 250'000;
    // After how long without an answer the main thread's stack is logged:
    // the first one starts the hang's entry.
    constexpr uint64_t SampleTimes[] = {Second / 2, 2 * Second, 5 * Second};
    constexpr int SampleCount = sizeof(SampleTimes) / sizeof(SampleTimes[0]);
    // Calls to the core on the main thread this long are logged.
    constexpr uint64_t SlowCoreCall = Second / 2;
    constexpr off_t MaxLogSize = 1024 * 1024;
    constexpr int MaxFrames = 48;
    // Read by this watch only, after start.
    QBTMainThreadStack g_mainStack;
    constexpr int ActionCount = 6;
    constexpr size_t ActionLength = 160;
    constexpr size_t CoreCallLength = 128;

    uint64_t now()
    {
        // Stands still while the Mac sleeps.
        return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    }

    double seconds(uint64_t nanoseconds)
    {
        return static_cast<double>(nanoseconds) / Second;
    }

    struct Action
    {
        uint64_t time;
        char text[ActionLength];
    };

    // What the main thread did last, guarded by g_lock: written by it and
    // read by the watch.
    os_unfair_lock g_lock = OS_UNFAIR_LOCK_INIT;
    Action g_actions[ActionCount];
    int g_actionTotal = 0;
    char g_coreCall[CoreCallLength];
    uint64_t g_coreCallStart = 0;

    // When the unanswered ping was sent, or 0.
    std::atomic<uint64_t> g_pingSent {0};
    std::atomic<uint64_t> g_pingAnswered {0};
    std::atomic<bool> g_isAppActive {false};

    // Set once on the main thread before use.
    dispatch_queue_t g_logQueue;
    NSString *g_logPath;
    NSDateFormatter *g_dateFormatter;

    void writeLog(NSDate *date, NSString *text)
    {
        if (g_logQueue == nil)
            return;
        dispatch_async(g_logQueue, ^
        {
            NSString *line = [NSString stringWithFormat:@"%@ %@\n", [g_dateFormatter stringFromDate:date], text];
            const char *path = g_logPath.fileSystemRepresentation;
            struct stat info;
            if ((stat(path, &info) == 0) && (info.st_size > MaxLogSize))
                rename(path, [g_logPath stringByAppendingString:@".bak"].fileSystemRepresentation);
            FILE *file = fopen(path, "a");
            if (file == nullptr)
                return;
            fputs(line.UTF8String, file);
            fclose(file);
        });
    }

    void noteAction(const char *text)
    {
        os_unfair_lock_lock(&g_lock);
        Action &action = g_actions[g_actionTotal % ActionCount];
        action.time = now();
        strlcpy(action.text, text, ActionLength);
        ++g_actionTotal;
        os_unfair_lock_unlock(&g_lock);
    }

    NSString *describeActions(uint64_t time)
    {
        Action actions[ActionCount];
        os_unfair_lock_lock(&g_lock);
        const int total = g_actionTotal;
        memcpy(actions, g_actions, sizeof(actions));
        os_unfair_lock_unlock(&g_lock);

        if (total == 0)
            return @"  last actions: none\n";
        NSMutableString *text = [NSMutableString stringWithString:@"  last actions:\n"];
        for (int i = std::max(0, total - ActionCount); i < total; ++i)
        {
            const Action &action = actions[i % ActionCount];
            [text appendFormat:@"    %8.2f s ago  %s\n", seconds(time - action.time), action.text];
        }
        return text;
    }

    NSString *describeCoreCall(uint64_t time)
    {
        char name[CoreCallLength];
        os_unfair_lock_lock(&g_lock);
        const uint64_t start = g_coreCallStart;
        strlcpy(name, g_coreCall, CoreCallLength);
        os_unfair_lock_unlock(&g_lock);

        if (start == 0)
            return @"  waiting for the core: no\n";
        return [NSString stringWithFormat:@"  waiting for the core: %s, for %.2f s\n", name, seconds(time - start)];
    }

    // When this thread was held up too, the whole app was: by the system,
    // as after waking from sleep, or by a debugger.
    NSString *describeHeld(uint64_t held)
    {
        if (held < Second / 2)
            return @"";
        return [NSString stringWithFormat:@"; this watch was held up too, for up to %.2f s", seconds(held)];
    }

    void logSample(int index, uint64_t waited, uint64_t time, uint64_t held)
    {
        uintptr_t frames[MaxFrames];
        const int count = g_mainStack.capture(frames, MaxFrames);
        NSMutableString *text = [NSMutableString string];
        if (index == 0)
        {
            [text appendFormat:@"hang: the main thread has not answered for %.2f s; the app is %@%@\n", seconds(waited),
                (g_isAppActive ? @"in front" : @"in the background"), describeHeld(held)];
        }
        else
        {
            [text appendFormat:@"hang: still no answer after %.2f s%@\n", seconds(waited), describeHeld(held)];
        }
        [text appendString:describeCoreCall(time)];
        if (index == 0)
            [text appendString:describeActions(time)];
        [text appendString:QBTMainThreadStack::describe(frames, count)];
        writeLog([NSDate date], [text substringToIndex:(text.length - 1)]);
    }

    void answer(void *)
    {
        g_pingAnswered.store(now());
        g_pingSent.store(0);
    }

    void *watch(void *)
    {
        pthread_setname_np("Quiltbit hang watch");
        bool isHung = false;
        uint64_t hangStart = 0;
        int samples = 0;
        // The longest this thread overslept since the ping was sent.
        uint64_t held = 0;
        uint64_t lastWake = now();
        for (;;)
        {
            usleep(PingInterval);
            const uint64_t time = now();
            const uint64_t slept = time - lastWake;
            lastWake = time;
            held = std::max(held, (slept > PingInterval * 1000ULL) ? (slept - PingInterval * 1000ULL) : 0);

            const uint64_t sent = g_pingSent.load();
            if (sent == 0)
            {
                if (isHung)
                {
                    writeLog([NSDate date], [NSString stringWithFormat:@"hang ended after %.2f s%@",
                        seconds(g_pingAnswered.load() - hangStart), describeHeld(held)]);
                }
                isHung = false;
                samples = 0;
                held = 0;
                g_pingSent.store(time);
                dispatch_async_f(dispatch_get_main_queue(), nullptr, answer);
                continue;
            }
            const uint64_t waited = time - sent;
            if ((samples < SampleCount) && (waited >= SampleTimes[samples]))
            {
                if (!isHung)
                {
                    isHung = true;
                    hangStart = sent;
                }
                logSample(samples, waited, time, held);
                ++samples;
            }
        }
        return nullptr;
    }
}

void QBTHangWatchCoreCallBegan(const char *className, const char *selectorName)
{
    if (!pthread_main_np())
        return;
    os_unfair_lock_lock(&g_lock);
    snprintf(g_coreCall, CoreCallLength, "%s.%s", className, selectorName);
    g_coreCallStart = now();
    os_unfair_lock_unlock(&g_lock);
}

void QBTHangWatchCoreCallEnded(void)
{
    if (!pthread_main_np())
        return;
    char name[CoreCallLength];
    os_unfair_lock_lock(&g_lock);
    const uint64_t start = g_coreCallStart;
    strlcpy(name, g_coreCall, CoreCallLength);
    g_coreCallStart = 0;
    os_unfair_lock_unlock(&g_lock);

    const uint64_t took = now() - start;
    if ((start != 0) && (took >= SlowCoreCall))
        writeLog([NSDate date], [NSString stringWithFormat:@"core call %s took %.2f s", name, seconds(took)]);
}

@implementation QBTHangWatch

+ (void)startWithLogFolder:(NSString *)folder
{
    NSAssert(NSThread.isMainThread, @"QBTHangWatch starts on the main thread");
    if (g_logQueue != nil)
        return;

    g_logPath = [folder stringByAppendingPathComponent:@"ui-hangs.log"];
    g_dateFormatter = [[NSDateFormatter alloc] init];
    g_dateFormatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    g_dateFormatter.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
    g_logQueue = dispatch_queue_create("Quiltbit hang log",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    dispatch_async(g_logQueue, ^
    {
        [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    });

    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    writeLog([NSDate date], [NSString stringWithFormat:@"watch started: %@ %@ (%@), process %d, core %@",
        NSBundle.mainBundle.bundleIdentifier, info[@"CFBundleShortVersionString"], info[@"CFBundleVersion"], getpid(),
        (QBTRemote.isActive ? @"in the background" : @"in the app")]);

    g_isAppActive.store(NSApp.isActive);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:NSApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *)
    {
        g_isAppActive.store(true);
    }];
    [center addObserverForName:NSApplicationDidResignActiveNotification object:nil queue:nil usingBlock:^(NSNotification *)
    {
        g_isAppActive.store(false);
    }];
    // Another app's spinning pointer looks like this app's.
    [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:NSWorkspaceDidActivateApplicationNotification object:nil
        queue:nil usingBlock:^(NSNotification *notification)
    {
        NSRunningApplication *app = notification.userInfo[NSWorkspaceApplicationKey];
        noteAction([NSString stringWithFormat:@"in front: %@", ((app.localizedName != nil) ? app.localizedName : @"?")].UTF8String);
    }];

    g_mainStack = QBTMainThreadStack::ofCurrentThread();

    pthread_attr_t attributes;
    pthread_attr_init(&attributes);
    pthread_attr_setdetachstate(&attributes, PTHREAD_CREATE_DETACHED);
    pthread_attr_set_qos_class_np(&attributes, QOS_CLASS_USER_INITIATED, 0);
    pthread_t thread;
    pthread_create(&thread, &attributes, watch, nullptr);
    pthread_attr_destroy(&attributes);
}

+ (void)noteAction:(NSString *)action
{
    noteAction(action.UTF8String);
}

+ (void)logEvent:(NSString *)event
{
    noteAction(event.UTF8String);
    writeLog([NSDate date], event);
}

+ (void)simulateCoreCallForSeconds:(double)seconds
{
    QBTHangWatchCoreCallBegan("QBTHangWatch", "simulatedCoreCall");
    dispatch_semaphore_t answered = dispatch_semaphore_create(0);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, static_cast<int64_t>(seconds * Second)),
        dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^
    {
        dispatch_semaphore_signal(answered);
    });
    dispatch_semaphore_wait(answered, DISPATCH_TIME_FOREVER);
    QBTHangWatchCoreCallEnded();
}

@end

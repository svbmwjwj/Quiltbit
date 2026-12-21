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

#import "qbtmainthreadstack.h"

#include <cstring>
#include <cxxabi.h>
#include <dlfcn.h>
#include <pthread.h>
#include <ptrauth.h>

namespace
{
    uintptr_t stripped(uintptr_t address)
    {
#if __has_feature(ptrauth_intrinsics)
        return reinterpret_cast<uintptr_t>(__builtin_ptrauth_strip(reinterpret_cast<void *>(address), ptrauth_key_return_address));
#else
        return address;
#endif
    }

    // Swift's symbols, and C++'s.
    char *demangled(const char *name)
    {
        using Demangle = char *(*)(const char *, size_t, char *, size_t *, uint32_t);
        static const auto swiftDemangle = reinterpret_cast<Demangle>(dlsym(RTLD_DEFAULT, "swift_demangle"));

        if (strncmp(name, "_Z", 2) == 0)
            return abi::__cxa_demangle(name, nullptr, nullptr, nullptr);
        return (swiftDemangle != nullptr) ? swiftDemangle(name, strlen(name), nullptr, nullptr, 0) : nullptr;
    }
}

QBTMainThreadStack QBTMainThreadStack::ofCurrentThread()
{
    const pthread_t thread = pthread_self();
    QBTMainThreadStack stack;
    stack.m_thread = pthread_mach_thread_np(thread);
    stack.m_stackHigh = reinterpret_cast<uintptr_t>(pthread_get_stackaddr_np(thread));
    stack.m_stackLow = stack.m_stackHigh - pthread_get_stacksize_np(thread);
    return stack;
}

int QBTMainThreadStack::capture(uintptr_t *frames, int maxCount) const
{
    if ((maxCount < 2) || (thread_suspend(m_thread) != KERN_SUCCESS))
        return 0;
    int count = 0;
    uintptr_t link = 0;
    uintptr_t frame = 0;
#if defined(__arm64__)
    arm_thread_state64_t state;
    mach_msg_type_number_t stateCount = ARM_THREAD_STATE64_COUNT;
    if (thread_get_state(m_thread, ARM_THREAD_STATE64, reinterpret_cast<thread_state_t>(&state), &stateCount) == KERN_SUCCESS)
    {
        frames[count++] = stripped(arm_thread_state64_get_pc(state));
        link = stripped(arm_thread_state64_get_lr(state));
        frame = arm_thread_state64_get_fp(state);
    }
#elif defined(__x86_64__)
    x86_thread_state64_t state;
    mach_msg_type_number_t stateCount = x86_THREAD_STATE64_COUNT;
    if (thread_get_state(m_thread, x86_THREAD_STATE64, reinterpret_cast<thread_state_t>(&state), &stateCount) == KERN_SUCCESS)
    {
        frames[count++] = state.__rip;
        frame = state.__rbp;
    }
#endif
    // A function that has not set up its frame yet returns to the link
    // register's address, which the frames then don't hold.
    if (link != 0)
        frames[count++] = link;
    bool isFirst = true;
    while ((count < maxCount) && (frame >= m_stackLow) && ((frame + 2 * sizeof(uintptr_t)) <= m_stackHigh)
        && ((frame % sizeof(uintptr_t)) == 0))
    {
        const auto *record = reinterpret_cast<const uintptr_t *>(frame);
        const uintptr_t next = record[0];
        const uintptr_t address = stripped(record[1]);
        if (address == 0)
            break;
        if (!(isFirst && (link != 0) && (address == link)))
            frames[count++] = address;
        isFirst = false;
        if (next <= frame)
            break;
        frame = next;
    }
    thread_resume(m_thread);
    return count;
}

NSString *QBTMainThreadStack::describe(const uintptr_t *frames, int count)
{
    if (count == 0)
        return @"  main thread: no stack\n";
    NSMutableString *text = [NSMutableString stringWithString:@"  main thread:\n"];
    for (int i = 0; i < count; ++i)
    {
        const uintptr_t address = frames[i];
        // A return address is the instruction after the call.
        Dl_info info {};
        if ((dladdr(reinterpret_cast<const void *>((i > 0) ? (address - 1) : address), &info) == 0) || (info.dli_fname == nullptr))
        {
            [text appendFormat:@"    %2d  ?  0x%lx\n", i, address];
            continue;
        }
        const char *slash = strrchr(info.dli_fname, '/');
        const char *image = (slash != nullptr) ? (slash + 1) : info.dli_fname;
        const uintptr_t offset = address - reinterpret_cast<uintptr_t>(info.dli_fbase);
        NSString *symbol = @"?";
        if (info.dli_sname != nullptr)
        {
            char *name = demangled(info.dli_sname);
            symbol = @((name != nullptr) ? name : info.dli_sname);
            free(name);
            if (symbol.length > 200)
                symbol = [[symbol substringToIndex:200] stringByAppendingString:@"…"];
            symbol = [symbol stringByAppendingFormat:@" + %lu", address - reinterpret_cast<uintptr_t>(info.dli_saddr)];
        }
        [text appendFormat:@"    %2d  %-24s +0x%-9lx %@\n", i, image, offset, symbol];
    }
    return text;
}

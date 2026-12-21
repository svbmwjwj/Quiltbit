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

// The call stack of one thread, as another thread sees it: for the hang
// watch, which reads the main thread's while it does not answer.

#pragma once

#import <Foundation/Foundation.h>

#include <cstdint>
#include <mach/mach.h>

class QBTMainThreadStack
{
public:
    /// The thread that calls this.
    static QBTMainThreadStack ofCurrentThread();

    /// The thread's return addresses, by its frame pointers, newest first;
    /// called from another thread. Takes no lock and allocates nothing
    /// while the thread is stopped, as it may hold the lock needed.
    int capture(uintptr_t *frames, int maxCount) const;

    /// One line for each address: its image, its offset in the image and
    /// its symbol, demangled.
    static NSString *describe(const uintptr_t *frames, int count);

private:
    thread_t m_thread = MACH_PORT_NULL;
    uintptr_t m_stackLow = 0;
    uintptr_t m_stackHigh = 0;
};

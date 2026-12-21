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

// Entry points between the C++ application and the SwiftUI front-end.
// Plain C, so that both C++ and Swift can include it.

#pragma once

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// Sets up the user interface and runs [NSApp run]. Implemented in Swift.
// Returns once the main loop has been stopped.
void qbt_macos_run_ui(void);

// Asks qBittorrent to quit, through QCoreApplication::exit(), so that it shuts
// down as it does for any other reason (signal, WebUI, finished downloads).
void qbt_macos_request_exit(void);

// Connects the app to the background core, starting it if needed, before
// the app would start a core of its own. Returns whether it did; if not,
// the app runs the core in its own process. Implemented in Swift.
bool qbt_macos_connect_core(void);

// Starts what runs beside the session in the background core: the safety
// services, notifications and the connection to the app. Implemented in
// Swift; called once the session exists.
void qbt_macos_start_core(void);

// Enforces PT/BT mode settings on DHT, PeX, Local Peer Discovery, anonymous
// mode, and auto-added trackers before the BitTorrent session reads them.
void qbt_macos_enforce_private_only(void);

#ifdef __cplusplus
}
#endif

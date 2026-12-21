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

import AppKit
import Darwin
import QBTBridge
import ServiceManagement

/// Called by main.cpp before it would start a core in this process. Connects
/// the app to QuiltbitCore, the background core that keeps seeding after
/// the app quits, starting it if needed. Returns false when the app should
/// run the core itself, as before: background activity is turned off for
/// Quiltbit, or the core could not be started.
@_cdecl("qbt_macos_connect_core")
public func connectCore() -> Bool {
    MainActor.assumeIsolated {
        // Before anything opens the profile.
        ConfigurationCommands.launchOutcome = ConfigurationFiles.applyPending()
        MigrationCommands.launchOutcome = MigrationFiles.applyPending()
        return CoreLauncher.connect()
    }
}

@MainActor
enum CoreLauncher {
    enum Status {
        /// The app works through the background core.
        case background
        /// Background activity is turned off for Quiltbit in System Settings.
        case turnedOff
        /// The core could not be started; the app runs it itself.
        case failed
        /// A test build, under another bundle identifier: the app runs the
        /// core itself and registers nothing with the system.
        case testBuild
    }

    /// The bundle identifier of the installed app. Builds under any other
    /// one are test builds (see build-release.sh --test), which must
    /// leave no background item in System Settings once they are deleted.
    private static let releaseBundleID = "io.github.svbmwjwj.quiltbit"

    static var isTestBuild: Bool {
        Bundle.main.bundleIdentifier != releaseBundleID
    }

    private(set) static var status = Status.failed

    private static let defaults = UserDefaults.standard
    private static let brokerBuildKey = "Background/BrokerBuild"
    /// Exit code of QuiltbitCore when the legal notice was not accepted.
    private static let legalNoticeExitCode: Int32 = 3

    static var broker: SMAppService {
        SMAppService.agent(plistName: (Bundle.main.bundleIdentifier ?? "") + ".broker.plist")
    }

    private static var executables: URL { Bundle.main.bundleURL.appending(path: "Contents/MacOS") }
    static var coreURL: URL { executables.appending(path: "QuiltbitCore") }
    private static var brokerURL: URL { executables.appending(path: "QuiltbitBroker") }

    static func connect() -> Bool {
        if isTestBuild {
            status = .testBuild
            // Left by a test build from before this check.
            if broker.status == .enabled {
                try? broker.unregister()
            }
            stopStrayCore()
            return false
        }
        status = registerBroker()
        if status == .background, !QBTRemote.brokerAnswers(withTimeout: 3) {
            // launchd refuses to start it: registered again too soon, or
            // still with the code requirement of an earlier build.
            NSLog("Quiltbit: the background agent doesn't start; registering it again")
            reregister(broker, pause: 8)
            if !QBTRemote.brokerAnswers(withTimeout: 3) {
                NSLog("Quiltbit: the background agent still doesn't start")
                status = .failed
            }
        }
        guard status == .background else {
            stopStrayCore()
            return false
        }
        guard let endpoint = runningCore() ?? waitForStrayCore() ?? startCore(), QBTRemote.connect(to: endpoint) else {
            NSLog("Quiltbit: no background core; running the core in the app")
            status = .failed
            stopStrayCore()
            return false
        }
        QBTRemote.onDisconnect = {
            MainActor.assumeIsolated { reconnect() }
        }
        return true
    }

    // MARK: Broker

    private static func registerBroker() -> Status {
        let service = broker
        // Each build has a new code identity, which launchd checks against
        // the one it registered: it refuses to start the broker, while the
        // status still says enabled, until the broker is registered again.
        let build = buildID(of: brokerURL)
        if service.status == .enabled, defaults.string(forKey: brokerBuildKey) != build {
            reregister(service, pause: 3)
        }
        switch service.status {
        case .notRegistered, .notFound:
            // macOS 27 says notFound, not notRegistered, for an agent that
            // was never registered.
            do {
                try service.register()
            } catch {
                NSLog("Quiltbit: can't register the background agent: \(error)")
                return .failed
            }
        case .requiresApproval:
            return .turnedOff
        case .enabled:
            break
        @unknown default:
            return .failed
        }
        switch service.status {
        case .enabled:
            defaults.set(build, forKey: brokerBuildKey)
            return .background
        case .requiresApproval:
            return .turnedOff
        default:
            return .failed
        }
    }

    /// launchd keeps the code requirement of the build it registered, and
    /// with ad-hoc signing each build has another one. Registering again
    /// replaces it only some seconds after unregistering: right away, the
    /// agent stays refused.
    private static func reregister(_ service: SMAppService, pause seconds: Double) {
        try? service.unregister()
        let deadline = Date.now.addingTimeInterval(5)
        while service.status == .enabled, Date.now < deadline {
            usleep(100_000)
        }
        usleep(UInt32(seconds * 1_000_000))
        do {
            try service.register()
        } catch {
            NSLog("Quiltbit: can't register the background agent again: \(error)")
        }
    }

    // MARK: Core

    /// The options of this app that pick the profile, which its core is
    /// started with.
    private static var profileArguments: [String] {
        QBTRemote.profileArguments(in: Array(CommandLine.arguments.dropFirst()))
    }

    /// The core the broker knows of, unless it runs an older build or
    /// another profile than this app was opened with: it is then shut down,
    /// so that a new one starts.
    private static func runningCore() -> NSXPCListenerEndpoint? {
        var pid: pid_t = 0
        guard let endpoint = QBTRemote.coreEndpoint(withTimeout: 3, processID: &pid),
              let coreBuild = QBTRemote.buildIDOfCore(at: endpoint)
        else { return nil }
        if coreBuild == buildID(of: coreURL) {
            // Asked only of a core of this build: older ones don't know the call.
            if QBTRemote.profileArgumentsOfCore(at: endpoint) == profileArguments {
                return endpoint
            }
            NSLog("Quiltbit: the background core uses another profile; restarting it")
            QBTRemote.shutDownCore(at: endpoint)
            waitForExit(of: pid, seconds: 120)
            return nil
        }
        NSLog("Quiltbit: the background core is from an older build; restarting it")
        QBTRemote.shutDownCore(at: endpoint)
        waitForExit(of: pid, seconds: 120)
        return nil
    }

    /// As QBTServiceHub.coreBuildID: the file's inode and modification
    /// time, which change when the app is replaced.
    private static func buildID(of url: URL) -> String {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return "" }
        return String(format: "%llu:%ld.%09ld", UInt64(info.st_ino), info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec)
    }

    /// A core that runs but is unknown to the broker, which was just
    /// registered again: given a few seconds to check in, then stopped, so
    /// that a new one can open the profile.
    private static func waitForStrayCore() -> NSXPCListenerEndpoint? {
        guard !strayCores().isEmpty else { return nil }
        let deadline = Date.now.addingTimeInterval(6)
        while Date.now < deadline {
            usleep(500_000)
            if let endpoint = runningCore() {
                return endpoint
            }
        }
        stopStrayCore()
        return nil
    }

    /// Starts QuiltbitCore as a child of the app, so that macOS shows the
    /// app as running in the background once the app quits, and waits for it
    /// to check in with the broker.
    private static func startCore(confirmingLegalNotice: Bool = false) -> NSXPCListenerEndpoint? {
        guard let pid = spawnCore(confirmingLegalNotice: confirmingLegalNotice) else { return nil }
        let deadline = Date.now.addingTimeInterval(60)
        while Date.now < deadline {
            var status: Int32 = 0
            if waitpid(pid, &status, WNOHANG) == pid {
                let code = (status & 0x7f) == 0 ? (status >> 8) & 0xff : -1
                if code == legalNoticeExitCode, !confirmingLegalNotice, acceptLegalNotice() {
                    return startCore(confirmingLegalNotice: true)
                }
                NSLog("Quiltbit: the background core exited at once, with status \(status)")
                return nil
            }
            var corePID: pid_t = 0
            if let endpoint = QBTRemote.coreEndpoint(withTimeout: 1, processID: &corePID), corePID == pid {
                return endpoint
            }
            usleep(250_000)
        }
        NSLog("Quiltbit: the background core didn't check in")
        return nil
    }

    private static func spawnCore(confirmingLegalNotice: Bool) -> pid_t? {
        // The options that pick the profile; the rest are the app's.
        var arguments = profileArguments
        if confirmingLegalNotice {
            arguments.append("--confirm-legal-notice")
        }
        let argv = ([coreURL.path] + arguments).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        for descriptor: Int32 in 0...2 {
            posix_spawn_file_actions_addopen(&actions, descriptor, "/dev/null", descriptor == 0 ? O_RDONLY : O_WRONLY, 0)
        }
        // In the app's process group and session, not a session of its own:
        // the Dock then counts it as the app's, and shows the app as running
        // in the background once the app quits. Signals blocked or ignored
        // here would carry over, and the core could not be stopped.
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var noSignals = sigset_t()
        var allSignals = sigset_t()
        sigemptyset(&noSignals)
        sigfillset(&allSignals)
        posix_spawnattr_setsigmask(&attributes, &noSignals)
        posix_spawnattr_setsigdefault(&attributes, &allSignals)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))
        var pid: pid_t = 0
        let result = posix_spawn(&pid, coreURL.path, &actions, &attributes, argv, environ)
        guard result == 0 else {
            NSLog("Quiltbit: can't start the background core: \(String(cString: strerror(result)))")
            return nil
        }
        return pid
    }

    /// Shows the notice the core can't, before the main window exists.
    private static func acceptLegalNotice() -> Bool {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.activate()
        let alert = NSAlert()
        alert.messageText = QBTLegalNotice.title
        alert.informativeText = QBTLegalNotice.message
        alert.addButton(withTitle: String(localized: "I Agree"))
        alert.addButton(withTitle: String(localized: "Quit"))
        guard alert.runModal() == .alertFirstButtonReturn else { exit(EXIT_SUCCESS) }
        return true
    }

    /// A core left running while background activity was turned off would
    /// hold the profile, and the app could not start its own.
    private static func stopStrayCore() {
        for pid in strayCores() {
            NSLog("Quiltbit: stopping the background core \(pid), which runs without the agent")
            kill(pid, SIGTERM)
            waitForExit(of: pid, seconds: 120)
        }
    }

    /// The processes running this app's QuiltbitCore, whatever their state.
    private static func strayCores() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) * 2)
        let found = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        let path = coreURL.path
        return pids.prefix(Int(max(found, 0))).filter { pid in
            pid > 0 && pid != getpid() && executablePath(of: pid) == path
        }
    }

    /// The path a process was started from, as given to exec. Unlike the
    /// path of its file, it stays known after an upgrade replaced the file.
    private static func executablePath(of pid: pid_t) -> String? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
        // argc, then the executable path, NUL-terminated.
        let start = MemoryLayout<Int32>.size
        guard let end = buffer[start..<size].firstIndex(of: 0) else { return nil }
        return String(decoding: buffer[start..<end], as: UTF8.self)
    }

    private static func waitForExit(of pid: pid_t, seconds: Double) {
        let deadline = Date.now.addingTimeInterval(seconds)
        while kill(pid, 0) == 0, Date.now < deadline {
            // A core this app started stays a zombie until reaped.
            var status: Int32 = 0
            if waitpid(pid, &status, WNOHANG) == pid { return }
            usleep(250_000)
        }
    }

    // MARK: Losing the core

    /// The core crashed or was stopped while the app runs: starts it again
    /// and reconnects, or quits when it can't.
    static func reconnect() {
        NSLog("Quiltbit: reconnecting to the background core")
        if let endpoint = runningCore() ?? startCore(), QBTRemote.connect(to: endpoint) {
            NotificationCenter.default.post(name: .coreReconnected, object: nil)
            return
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Quiltbit lost its connection to the background core.")
        alert.informativeText = String(localized: "Open Quiltbit again to restart it.")
        alert.runModal()
        exit(EXIT_FAILURE)
    }
}

extension Notification.Name {
    /// Posted once the app is connected to a new background core, whose
    /// listeners must be set again.
    static let coreReconnected = Notification.Name("QuiltbitCoreReconnected")
}

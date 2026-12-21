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
import QBTBridge
import QuiltbitServices
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// Called by the main-loop dispatcher in place of Qt's own wait for events.
/// AppKit owns the app's life cycle rather than SwiftUI's `App`, because
/// `App.main()` never returns, and Quiltbit must get to shut down.
@_cdecl("qbt_macos_run_ui")
public func runUI() {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.delegate = AppDelegate.shared
        app.mainMenu = MainMenu.make()
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let shared = AppDelegate()

    private(set) lazy var model = SessionModel()
    private var mainWindow: NSWindow?
    private var settingsWindow: NSWindow?

    /// Opened by macOS at login, as a login item.
    private var isLaunchedAtLogin = false
    /// Quitting for a new instance to take over, without asking.
    private var isRestarting = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        isLaunchedAtLogin = event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        HangLog.start()
        // At login, by default, only the background core is wanted.
        let isWindowWanted = !isLaunchedAtLogin || LoginItem.opensWindow
        if isWindowWanted {
            showMainWindow()
        }
        DesktopIntegration.shared.start(model: model)
        if !QBTRemote.isActive {
            // Otherwise they run beside the background core.
            CoreServices.start { volumeName, freeSpace in
                DesktopIntegration.shared.notifyLowSpace(volumeName: volumeName, freeSpace: freeSpace)
            }
            FixedSettings.apply()
        }
        guard isWindowWanted else {
            if QBTRemote.isActive {
                // The core started and seeds; the app leaves, and macOS
                // shows it as running in the background.
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
            return
        }
        NSApp.activate()
        showLegalNoticeIfNeeded {
            if let window = self.mainWindow { MigrationOffer.showIfNeeded(in: window) }
        }
        ConfigurationCommands.showLaunchOutcome()
        MigrationCommands.showLaunchOutcome()
    }

    /// Shown once, on first launch, as the Qt UI does before its window;
    /// then calls `next`.
    private func showLegalNoticeIfNeeded(then next: @escaping () -> Void) {
        guard !QBTLegalNotice.isAccepted, let window = mainWindow else {
            next()
            return
        }
        let alert = NSAlert()
        alert.messageText = QBTLegalNotice.title
        alert.informativeText = QBTLegalNotice.message
        alert.beginSheetModal(for: window) { _ in
            QBTLegalNotice.accept()
            next()
        }
    }

    /// Hands quitting to Qt, which stops this run loop and shuts down, and
    /// then lets AppKit end the process. Until then the quit is pending, not
    /// cancelled, so that logging out or shutting down waits for it.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if QBTRemote.isActive {
            // The background core keeps seeding; only "Quit Completely"
            // stops it, after asking.
            return .terminateNow
        }
        guard isRestarting || (confirmQuitWithoutBackground() && DesktopIntegration.shared.shouldQuit()) else { return .terminateCancel }
        mainWindow?.orderOut(nil)
        settingsWindow?.orderOut(nil)
        // Qt shuts the core down within qbt_macos_request_exit(), and
        // AppKit's run loop then serves what is still queued before it stops.
        CoreTorrents.shared.shutDown()
        qbt_macos_request_exit()
        return .terminateLater
    }

    /// Once, when background activity is turned off for Quiltbit: says that
    /// quitting stops seeding, which it no longer did since then.
    private func confirmQuitWithoutBackground() -> Bool {
        let shownKey = "Background/TurnedOffReminderShown"
        guard CoreLauncher.status == .turnedOff, !UserDefaults.standard.bool(forKey: shownKey) else { return true }
        UserDefaults.standard.set(true, forKey: shownKey)
        let alert = NSAlert()
        alert.messageText = String(localized: "Quitting stops seeding")
        alert.informativeText = String(localized: "Background activity is turned off for Quiltbit in System Settings, so its torrents stop when you quit. Allow Quiltbit in Login Items & Extensions to keep seeding after quitting.")
        alert.addButton(withTitle: String(localized: "Quit"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.addButton(withTitle: String(localized: "Open Login Items Settings…"))
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return true
        case .alertThirdButtonReturn:
            SMAppService.openSystemSettingsLoginItems()
            return false
        default:
            return false
        }
    }

    /// Quits the app and stops the background core, which then stops
    /// seeding, as quitting did before the core ran in the background.
    @objc func quitCompletely() {
        guard QBTRemote.isActive else {
            NSApp.terminate(nil)
            return
        }
        guard DesktopIntegration.shared.shouldQuit() else { return }
        QBTServiceHub.shutDownCore()
        NSApp.terminate(nil)
    }

    /// Quits for a new instance, which waits for this one, without asking.
    func terminateForRestart() {
        isRestarting = true
        NSApp.terminate(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { showMainWindow() }
        return true
    }

    /// `.torrent` files opened in Finder, and magnet links opened anywhere.
    func application(_ application: NSApplication, open urls: [URL]) {
        model.add(urls.map { $0.isFileURL ? $0.path : $0.absoluteString })
    }

    @objc func showMainWindow() {
        if mainWindow == nil {
            let controller = NSHostingController(rootView: MainView().environment(model))
            // Not .title: bridged from the pages' navigation titles, the
            // window was titled "Untitled".
            controller.sceneBridgingOptions = [.toolbars]
            let window = NSWindow(contentViewController: controller)
            window.title = "Quiltbit"
            // Not .fullSizeContentView: the toolbar, with the window
            // buttons, is one bar across the window above the pages, as
            // nothing is drawn under it.
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 1360, height: 760))
            window.setFrameAutosaveName("MainWindow")
            mainWindow = window
        }
        mainWindow?.makeKeyAndOrderFront(nil)
    }

    /// The standard About window, without the build number that it shows in
    /// parentheses after the version by default.
    @objc func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options: [.version: ""])
    }

    @objc func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: SettingsTabViewController(model: model))
            window.styleMask = [.titled, .closable]
            window.toolbarStyle = .preference
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func showTransfers() { show(.transfers) }
    @objc func showStatistics() { show(.statistics) }

    private func show(_ page: MainPage) {
        showMainWindow()
        model.page = page
    }

    @objc func addTorrentFiles() {
        showMainWindow()
        AppActions.addTorrentFiles(model)
    }

    @objc func addTorrentLinks() {
        showMainWindow()
        model.isAddingLinks = true
    }

    @objc func exportConfiguration() { ConfigurationCommands.exportConfiguration() }
    @objc func importConfiguration() { ConfigurationCommands.importConfiguration() }

    @objc func newCategory() {
        showMainWindow()
        model.editedCategory = .create
    }

    // MARK: Torrent menu, acting on the table's selection

    @objc func openSelected() { model.open(model.selection) }
    @objc func startSelected() { model.start(model.selection) }
    @objc func stopSelected() { model.stop(model.selection) }
    @objc func recheckSelected() { model.recheck(model.selection) }
    @objc func reannounceSelected() { model.reannounce(model.selection) }
    @objc func revealSelected() { model.revealInFinder(model.selection) }
    @objc func copyMagnetLinks() { model.copyMagnetLinks(model.selection) }
    @objc func removeSelected() { model.requestRemoval(model.torrents(model.selection)) }
    @objc func moveSelectedUp() { model.moveInQueue(model.selection, .up) }
    @objc func moveSelectedDown() { model.moveInQueue(model.selection, .down) }
    @objc func moveSelectedToTop() { model.moveInQueue(model.selection, .top) }
    @objc func moveSelectedToBottom() { model.moveInQueue(model.selection, .bottom) }
    @objc func toggleDetails() { model.isDetailsShown.toggle() }
    @objc func sizeTorrentColumnsToFit() { model.columnFitRequest += 1 }
    @objc func toggleAlternativeSpeedLimits() { model.toggleAlternativeSpeedLimits() }
}

extension AppDelegate: NSMenuItemValidation {
    private static let selectionActions: Set<Selector> = [
        #selector(startSelected), #selector(stopSelected), #selector(recheckSelected),
        #selector(reannounceSelected), #selector(revealSelected),
        #selector(removeSelected), #selector(openSelected)
    ]

    private static let queueActions: Set<Selector> = [
        #selector(moveSelectedUp), #selector(moveSelectedDown),
        #selector(moveSelectedToTop), #selector(moveSelectedToBottom)
    ]

    private static let pageActions: [Selector?: MainPage] = [
        #selector(showTransfers): .transfers, #selector(showStatistics): .statistics
    ]

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(copyMagnetLinks) {
            let selected = model.torrents(model.selection)
            let show = model.isBTMode && !selected.isEmpty && selected.allSatisfy { !$0.isPrivateTorrent }
            menuItem.isHidden = !show
            return show
        }
        if let action = menuItem.action, Self.selectionActions.contains(action) {
            return !model.selection.isEmpty
        }
        if let action = menuItem.action, Self.queueActions.contains(action) {
            return !model.selection.isEmpty && model.isQueueingEnabled
        }
        if menuItem.action == #selector(toggleDetails) {
            menuItem.title = model.isDetailsShown ? String(localized: "Hide Details") : String(localized: "Show Details")
            return model.page == .transfers
        }
        if menuItem.action == #selector(sizeTorrentColumnsToFit) {
            return model.page == .transfers
        }
        if let page = Self.pageActions[menuItem.action] {
            menuItem.state = model.page == page ? .on : .off
            return true
        }
        if menuItem.action == #selector(toggleAlternativeSpeedLimits) {
            menuItem.state = model.isAlternativeSpeedEnabled ? .on : .off
        }
        return true
    }
}

@MainActor
enum AppActions {
    static func addTorrentFiles(_ model: SessionModel) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [UTType(filenameExtension: "torrent") ?? .data]
        panel.message = String(localized: "Choose torrent files to add")
        if panel.runModal() == .OK {
            model.add(panel.urls.map(\.path), category: model.selectedCategory)
        }
    }
}

@MainActor
private enum MainMenu {
    static func make() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(submenu(appMenu()))
        menu.addItem(submenu(fileMenu()))
        menu.addItem(submenu(editMenu()))
        menu.addItem(submenu(viewMenu()))
        menu.addItem(submenu(torrentMenu()))
        let window = windowMenu()
        menu.addItem(submenu(window))
        NSApp.windowsMenu = window
        return menu
    }

    private static func submenu(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private static func item(_ title: String, _ action: Selector?, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = target
        return item
    }

    private static func appMenu() -> NSMenu {
        let menu = NSMenu(title: "Quiltbit")
        menu.addItem(item(String(localized: "About Quiltbit"), #selector(AppDelegate.showAbout), target: AppDelegate.shared))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Settings…"), #selector(AppDelegate.showSettings), ",", target: AppDelegate.shared))
        menu.addItem(.separator())
        let services = NSMenu(title: String(localized: "Services"))
        menu.addItem(submenu(services))
        NSApp.servicesMenu = services
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Hide Quiltbit"), #selector(NSApplication.hide(_:)), "h"))
        menu.addItem(item(String(localized: "Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        menu.addItem(item(String(localized: "Show All"), #selector(NSApplication.unhideAllApplications(_:))))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Quit Quiltbit"), #selector(NSApplication.terminate(_:)), "q"))
        if QBTRemote.isActive {
            // Shown in place of Quit while Option is held.
            let quitCompletely = item(String(localized: "Quit Quiltbit Completely"), #selector(AppDelegate.quitCompletely), "q", [.command, .option], target: AppDelegate.shared)
            quitCompletely.isAlternate = true
            menu.addItem(quitCompletely)
        }
        return menu
    }

    private static func fileMenu() -> NSMenu {
        let delegate = AppDelegate.shared
        let menu = NSMenu(title: String(localized: "File"))
        menu.addItem(item(String(localized: "Add Torrent File…"), #selector(AppDelegate.addTorrentFiles), "o", target: delegate))
        menu.addItem(item(String(localized: "Add Torrent Link…"), #selector(AppDelegate.addTorrentLinks), "o", [.command, .shift], target: delegate))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "New Category…"), #selector(AppDelegate.newCategory), "n", [.command, .shift], target: delegate))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Export Configuration…"), #selector(AppDelegate.exportConfiguration), target: delegate))
        menu.addItem(item(String(localized: "Import Configuration…"), #selector(AppDelegate.importConfiguration), target: delegate))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Close Window"), #selector(NSWindow.performClose(_:)), "w"))
        return menu
    }

    private static func editMenu() -> NSMenu {
        let menu = NSMenu(title: String(localized: "Edit"))
        menu.addItem(item(String(localized: "Undo"), Selector(("undo:")), "z"))
        menu.addItem(item(String(localized: "Redo"), Selector(("redo:")), "z", [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Cut"), #selector(NSText.cut(_:)), "x"))
        menu.addItem(item(String(localized: "Copy"), #selector(NSText.copy(_:)), "c"))
        menu.addItem(item(String(localized: "Paste"), #selector(NSText.paste(_:)), "v"))
        menu.addItem(item(String(localized: "Select All"), #selector(NSText.selectAll(_:)), "a"))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Find"), #selector(NSResponder.performTextFinderAction(_:)), "f"))
        return menu
    }

    private static func viewMenu() -> NSMenu {
        let delegate = AppDelegate.shared
        let menu = NSMenu(title: String(localized: "View"))
        menu.addItem(item(String(localized: "Customize Toolbar…"), #selector(NSWindow.runToolbarCustomizationPalette(_:))))
        menu.addItem(item(String(localized: "Show Details"), #selector(AppDelegate.toggleDetails), "i", [.command, .option], target: delegate))
        menu.addItem(item(String(localized: "Size All Columns to Fit"), #selector(AppDelegate.sizeTorrentColumnsToFit), target: delegate))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Transfers"), #selector(AppDelegate.showTransfers), "1", target: delegate))
        menu.addItem(item(String(localized: "Statistics"), #selector(AppDelegate.showStatistics), "2", target: delegate))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Alternative Speed Limits"), #selector(AppDelegate.toggleAlternativeSpeedLimits), "l", [.command, .shift], target: delegate))
        return menu
    }

    private static func torrentMenu() -> NSMenu {
        let delegate = AppDelegate.shared
        let menu = NSMenu(title: String(localized: "Torrent"))
        let down = String(UnicodeScalar(NSDownArrowFunctionKey)!)
        let up = String(UnicodeScalar(NSUpArrowFunctionKey)!)
        menu.addItem(item(String(localized: "Open"), #selector(AppDelegate.openSelected), down, target: delegate))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Start"), #selector(AppDelegate.startSelected), "r", target: delegate))
        menu.addItem(item(String(localized: "Stop"), #selector(AppDelegate.stopSelected), ".", target: delegate))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Move Up"), #selector(AppDelegate.moveSelectedUp), up, [.command, .option], target: delegate))
        menu.addItem(item(String(localized: "Move Down"), #selector(AppDelegate.moveSelectedDown), down, [.command, .option], target: delegate))
        menu.addItem(item(String(localized: "Move to Top"), #selector(AppDelegate.moveSelectedToTop), up, [.command, .option, .shift], target: delegate))
        menu.addItem(item(String(localized: "Move to Bottom"), #selector(AppDelegate.moveSelectedToBottom), down, [.command, .option, .shift], target: delegate))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Force Recheck"), #selector(AppDelegate.recheckSelected), target: delegate))
        menu.addItem(item(String(localized: "Force Reannounce"), #selector(AppDelegate.reannounceSelected), "r", [.command, .shift], target: delegate))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Show in Finder"), #selector(AppDelegate.revealSelected), "r", [.command, .option], target: delegate))
        menu.addItem(item(String(localized: "Copy Magnet Link"), #selector(AppDelegate.copyMagnetLinks), "c", [.command, .option], target: delegate))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Remove…"), #selector(AppDelegate.removeSelected), "\u{8}", target: delegate))
        return menu
    }

    private static func windowMenu() -> NSMenu {
        let menu = NSMenu(title: String(localized: "Window"))
        menu.addItem(item(String(localized: "Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m"))
        menu.addItem(item(String(localized: "Zoom"), #selector(NSWindow.performZoom(_:))))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Quiltbit"), #selector(AppDelegate.showMainWindow), "0", target: AppDelegate.shared))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Bring All to Front"), #selector(NSApplication.arrangeInFront(_:))))
        return menu
    }
}

// From the app's string catalog, not Qt's: the notice can be shown before
// the app has a Qt application, whose translations would apply.
extension QBTLegalNotice {
    static var title: String { String(localized: "Legal Notice") }

    static var message: String {
        String(localized: "Quiltbit is a file sharing program. When you run a torrent, its data will be made available to others by means of upload. Any content you share is your sole responsibility.")
            + "\n\n" + String(localized: "No further notices will be issued.")
    }
}

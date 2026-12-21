# Native macOS user interface: an Objective-C++ bridge over the core,
# and a SwiftUI front-end that imports the bridge as a Clang module.

add_library(qbt_macos_bridge STATIC
    bridge/bridgeutils.h
    bridge/corefeatureflags.h
    bridge/mainloopdispatcher.h
    bridge/qbtaddtorrent.h
    bridge/qbtadvancedsettings.h
    bridge/qbtbehaviorsettings.h
    bridge/qbtbittorrentsettings.h
    bridge/qbtbridge.h
    bridge/qbtbrokerprotocol.h
    bridge/qbtconnectionsettings.h
    bridge/qbtcoreprotocol.h
    bridge/qbtcoreserver.h
    bridge/qbtcorefeatures.h
    bridge/qbtdesktop.h
    bridge/qbtdetails.h
    bridge/qbtdownloadsettings.h
    bridge/qbtentry.h
    bridge/qbthangwatch.h
    bridge/qbtmainthreadstack.h
    bridge/qbtmigration.h
    bridge/qbtmigrationsupport.h
    bridge/qbtmovequeue.h
    bridge/qbtprivateonly.h
    bridge/qbtqueuepositions.h
    bridge/qbtremote.h
    bridge/qbtrss.h
    bridge/qbtservicehub.h
    bridge/qbtsettings.h
    bridge/qbtskippedfiles.h
    bridge/qbtspeedsettings.h
    bridge/qbttorrentoptions.h
    bridge/qbtwebuisettings.h
    bridge/qbtwire.h
    bridge/settingsmacros.h
    bridge/mainloopdispatcher.mm
    bridge/qbtaddtorrent.mm
    bridge/qbtaddtorrentdefaults.mm
    bridge/qbtadvancedsettings.mm
    bridge/qbtbehaviorsettings.mm
    bridge/qbtbittorrentsettings.mm
    bridge/qbtbridge.mm
    bridge/qbtconnectionsettings.mm
    bridge/qbtcoreserver.mm
    bridge/qbtcorefeatures.mm
    bridge/qbtdesktop.mm
    bridge/qbtdetails.mm
    bridge/qbtdownloadsettings.mm
    bridge/qbthangwatch.mm
    bridge/qbtmainthreadstack.mm
    bridge/qbtmigration.mm
    bridge/qbtmigrationremote.mm
    bridge/qbtmigrationtransmission.mm
    bridge/qbtmovequeue.mm
    bridge/qbtprivateonly.mm
    bridge/qbtqueuepositions.mm
    bridge/qbtremote.mm
    bridge/qbtrss.mm
    bridge/qbtservicehub.mm
    bridge/qbtsettings.mm
    bridge/qbtskippedfiles.mm
    bridge/qbtspeedsettings.mm
    bridge/qbttorrentoptions.mm
    bridge/qbtwebuisettings.mm
    bridge/qbtwire.mm
)
target_link_libraries(qbt_macos_bridge
    PUBLIC Qt::CorePrivate
    PRIVATE qbt_base "-framework AppKit"
)
target_compile_options(qbt_macos_bridge PRIVATE -fobjc-arc)

# The launch agent through which the app finds the background core. Plain
# Objective-C, compiled as Objective-C++ (the language CMake knows here),
# with Foundation only; qbt_app copies it into its bundle.
add_executable(qbt_macos_broker broker/main.mm)
set_target_properties(qbt_macos_broker PROPERTIES
    OUTPUT_NAME QuiltbitBroker
    AUTOMOC OFF AUTOUIC OFF AUTORCC OFF
)
target_include_directories(qbt_macos_broker PRIVATE bridge)
target_compile_options(qbt_macos_broker PRIVATE -fobjc-arc)
target_link_libraries(qbt_macos_broker PRIVATE "-framework Foundation")

# The services that keep the session safe without a window (disk space,
# drives, storage tuning, moves). A module of their own, so
# that the process hosting the core can run them without the user interface.
# Kept apart from qbt_base on purpose: the C++ compile options that qbt_base
# exports would otherwise be handed to swiftc.
add_library(qbt_macos_services STATIC
    services/CoreServices.swift
    services/CoreTorrents.swift
    services/TrackerHistory.swift
    services/storage/DriveMonitor.swift
    services/storage/MoveMonitor.swift
    services/storage/SpaceGuard.swift
    services/storage/StorageTuning.swift
    services/storage/Volumes.swift
)
set_target_properties(qbt_macos_services PROPERTIES
    Swift_MODULE_NAME QuiltbitServices
    AUTOMOC OFF AUTOUIC OFF AUTORCC OFF
)

add_library(qbt_macos_ui STATIC
    ui/AddTorrentContent.swift
    ui/AddTorrentDialog.swift
    ui/AddTorrentFileList.swift
    ui/AddTorrentForm.swift
    ui/AddTorrentWindows.swift
    ui/AppDelegate.swift
    ui/AppRegistration.swift
    ui/CoreHost.swift
    ui/CoreLauncher.swift
    ui/DesktopIntegration.swift
    ui/details/DetailsBar.swift
    ui/details/DetailsBarCustomization.swift
    ui/details/DetailsBarItem.swift
    ui/details/FloatingDetails.swift
    ui/details/GeneralTab.swift
    ui/details/TorrentDetails.swift
    ui/DockTileView.swift
    ui/FilesTab.swift
    ui/files/FileKind.swift
    ui/files/FileListModel.swift
    ui/files/FileTree.swift
    ui/files/PopUpMenuText.swift
    ui/filter/FilterMenu.swift
    ui/filter/FilterMenuIcon.swift
    ui/filter/ManageCategoriesSheet.swift
    ui/filter/ManageTagsSheet.swift
    ui/filter/SavedFilterState.swift
    ui/FilterToolbarField.swift
    ui/Formatting.swift
    ui/GeneralPane.swift
    ui/HangLog.swift
    ui/InspectorLists.swift
    ui/MainView.swift
    ui/MenuBarItem.swift
    ui/Models.swift
    ui/Notifier.swift
    ui/profile/ConfigurationCommands.swift
    ui/profile/ConfigurationFiles.swift
    ui/profile/MigrationCommands.swift
    ui/profile/MigrationDetection.swift
    ui/profile/MigrationFiles.swift
    ui/profile/MigrationRemote.swift
    ui/profile/MigrationSources.swift
    ui/QuickLookPreview.swift
    ui/SessionModel.swift
    ui/SettingsView.swift
    ui/settings/BackupPane.swift
    ui/settings/DownloadsPane.swift
    ui/settings/FixedSettings.swift
    ui/settings/NetworkPane.swift
    ui/settings/RemoteImportSheet.swift
    ui/settings/NotificationsPane.swift
    ui/settings/SeedingPane.swift
    ui/settings/SettingsColumns.swift
    ui/settings/WebUIPane.swift
    ui/settings/WebUISections.swift
    ui/Sheets.swift
    ui/statistics/StatisticsPage.swift
    ui/statistics/TrackerStatistics.swift
    ui/statistics/TrackerTrendChart.swift
    ui/style/Density.swift
    ui/style/Metrics.swift
    ui/style/Palette.swift
    ui/TableColumnFitting.swift
    ui/TorrentActions.swift
    ui/TorrentLimitsSheet.swift
    ui/TorrentMenu.swift
    ui/TorrentOptionsMenu.swift
    ui/TorrentQueueDrag.swift
    ui/TorrentSheets.swift
    ui/TorrentTableColumns.swift
    ui/TorrentTableView.swift
    ui/TransfersPage.swift
    ui/TransfersToolbar.swift
)
set_target_properties(qbt_macos_ui PROPERTIES AUTOMOC OFF AUTOUIC OFF AUTORCC OFF)
target_link_libraries(qbt_macos_ui PUBLIC qbt_macos_services)
foreach(target IN ITEMS qbt_macos_services qbt_macos_ui)
    target_compile_options(${target} PRIVATE
        "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-I ${CMAKE_CURRENT_SOURCE_DIR}/bridge>"
        "$<$<COMPILE_LANGUAGE:Swift>:-parse-as-library>"
        "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-swift-version 6>"
    )
endforeach()
# swiftc lists the strings it finds, for qbt_macos_update_strings below.
set(QBT_MACOS_STRINGSDATA_DIR "${CMAKE_CURRENT_BINARY_DIR}/stringsdata")
target_compile_options(qbt_macos_ui PRIVATE
    "$<$<COMPILE_LANGUAGE:Swift>:-emit-localized-strings>"
    "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-emit-localized-strings-path ${QBT_MACOS_STRINGSDATA_DIR}>"
)

# CMake does not hand the deployment target to swiftc by itself.
if (CMAKE_OSX_DEPLOYMENT_TARGET)
    foreach(target IN ITEMS qbt_macos_services qbt_macos_ui)
        target_compile_options(${target} PRIVATE
            "$<$<COMPILE_LANGUAGE:Swift>:SHELL:-target ${CMAKE_SYSTEM_PROCESSOR}-apple-macosx${CMAKE_OSX_DEPLOYMENT_TARGET}>"
        )
    endforeach()
endif()

# The Swift objects name the libraries they need (autolink), so linking with
# clang++ works once it can find the Swift runtime and compatibility libraries.
execute_process(COMMAND xcrun --show-sdk-path OUTPUT_VARIABLE QBT_MACOS_SDK OUTPUT_STRIP_TRAILING_WHITESPACE)
execute_process(COMMAND xcrun --find swiftc OUTPUT_VARIABLE QBT_SWIFTC OUTPUT_STRIP_TRAILING_WHITESPACE)
get_filename_component(QBT_SWIFT_TOOLCHAIN_DIR "${QBT_SWIFTC}" DIRECTORY)
target_link_options(qbt_macos_services INTERFACE
    "-L${QBT_MACOS_SDK}/usr/lib/swift"
    "-L${QBT_SWIFT_TOOLCHAIN_DIR}/../lib/swift/macosx"
    "-Wl,-rpath,/usr/lib/swift"
)

# Translations: a string catalog, compiled into .lproj folders that qbt_app
# copies into its bundle.
set(QBT_MACOS_STRING_CATALOG "${CMAKE_CURRENT_SOURCE_DIR}/resources/Localizable.xcstrings")
set(QBT_MACOS_STRINGS_DIR "${CMAKE_CURRENT_BINARY_DIR}/strings")
add_custom_command(
    OUTPUT "${QBT_MACOS_STRINGS_DIR}/zh-Hans.lproj/Localizable.strings"
    COMMAND ${CMAKE_COMMAND} -E make_directory "${QBT_MACOS_STRINGS_DIR}"
    COMMAND xcrun xcstringstool compile "${QBT_MACOS_STRING_CATALOG}" --output-directory "${QBT_MACOS_STRINGS_DIR}"
    DEPENDS "${QBT_MACOS_STRING_CATALOG}"
    VERBATIM
)
add_custom_target(qbt_macos_strings DEPENDS "${QBT_MACOS_STRINGS_DIR}/zh-Hans.lproj/Localizable.strings")

# Adds strings that are new in the Swift sources to the catalog. swiftc
# writes one .stringsdata file for each source file.
get_target_property(QBT_MACOS_UI_SOURCES qbt_macos_ui SOURCES)
set(QBT_MACOS_STRINGSDATA_FILES)
foreach(source IN LISTS QBT_MACOS_UI_SOURCES)
    get_filename_component(name "${source}" NAME_WE)
    list(APPEND QBT_MACOS_STRINGSDATA_FILES "${QBT_MACOS_STRINGSDATA_DIR}/${name}.stringsdata")
endforeach()
add_custom_target(qbt_macos_update_strings
    COMMAND xcrun xcstringstool sync "${QBT_MACOS_STRING_CATALOG}" --stringsdata ${QBT_MACOS_STRINGSDATA_FILES}
    DEPENDS qbt_macos_ui
    VERBATIM
)

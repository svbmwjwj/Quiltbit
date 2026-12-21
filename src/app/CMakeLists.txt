file(GLOB QBT_TS_FILES "${qBittorrent_SOURCE_DIR}/src/lang/*.ts")
# Custom target to update .ts files and include new strings from source files
# Depends on Qt's LinguistTools
get_target_property(QT_LUPDATE_EXECUTABLE Qt::lupdate IMPORTED_LOCATION)
add_custom_target(qbt_update_translations
                    COMMAND ${QT_LUPDATE_EXECUTABLE} -extensions ui,c,c++,cc,cpp,cxx,ch,h,h++,hh,hpp,hxx
                                                     ${qBittorrent_SOURCE_DIR}
                                                     -ts ${QBT_TS_FILES}
                    WORKING_DIRECTORY "${qBittorrent_SOURCE_DIR}"
                    VERBATIM
                    COMMAND_EXPAND_LISTS)

# Generate and configure translation files
# -----------------------------------------------------------------------------
# -----------------------------------------------------------------------------
# Based on https://gist.github.com/giraldeau/546ba5512a74dfe9d8ea0862d66db412
set_source_files_properties(${QBT_TS_FILES} PROPERTIES OUTPUT_LOCATION "${qBittorrent_BINARY_DIR}/src/lang")
qt_add_translation(QBT_QM_FILES ${QBT_TS_FILES} OPTIONS -removeidentical -silent)
configure_file("${qBittorrent_SOURCE_DIR}/src/lang/lang.qrc" "${qBittorrent_BINARY_DIR}/src/lang/lang.qrc" COPYONLY)

if (WEBUI)
    file(GLOB QBT_WEBUI_TS_FILES "${qBittorrent_SOURCE_DIR}/src/webui/www/translations/*.ts")
    set_source_files_properties(${QBT_WEBUI_TS_FILES}
        PROPERTIES OUTPUT_LOCATION "${qBittorrent_BINARY_DIR}/src/webui/www/translations")
    qt_add_translation(QBT_WEBUI_QM_FILES ${QBT_WEBUI_TS_FILES} OPTIONS -removeidentical -silent)
    configure_file("${qBittorrent_SOURCE_DIR}/src/webui/www/translations/webui_translations.qrc"
        "${qBittorrent_BINARY_DIR}/src/webui/www/translations/webui_translations.qrc" COPYONLY)
endif()

# Executable target configuration
# -----------------------------------------------------------------------------
# -----------------------------------------------------------------------------
add_executable(qbt_app)

target_sources(qbt_app PRIVATE
    # headers
    application.h
    applicationinstancemanager.h
    cmdoptions.h
    filelogger.h
    legalnotice.h
    qtlocalpeer/qtlocalpeer.h
    signalhandler.h
    upgrade.h

    # sources
    application.cpp
    applicationinstancemanager.cpp
    cmdoptions.cpp
    filelogger.cpp
    legalnotice.cpp
    main.cpp
    qtlocalpeer/qtlocalpeer.cpp
    signalhandler.cpp
    upgrade.cpp

    # resources
    "${qBittorrent_SOURCE_DIR}/src/icons/icons.qrc"
    "${qBittorrent_SOURCE_DIR}/src/searchengine/searchengine.qrc"
    ${QBT_QM_FILES}
    "${qBittorrent_BINARY_DIR}/src/lang/lang.qrc" # yes, it's supposed to be "*_BINARY_DIR"
)

target_link_libraries(qbt_app PRIVATE
    qbt_base
)

set_target_properties(qbt_app PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}")
if (MACOS_NATIVE_UI)
    set_target_properties(qbt_app PROPERTIES OUTPUT_NAME Quiltbit)
elseif (GUI)
    set_target_properties(qbt_app PROPERTIES OUTPUT_NAME qbittorrent)
else()
    set_target_properties(qbt_app PROPERTIES OUTPUT_NAME qbittorrent-nox)
endif()

# Additional platform specific configuration
# -----------------------------------------------------------------------------
# -----------------------------------------------------------------------------
if (CMAKE_SYSTEM_NAME STREQUAL "Darwin")
    include(FindQtTranslations)
    qbt_get_qt_translations(QT_TRANSLATIONS)
    set_source_files_properties(${QT_TRANSLATIONS} PROPERTIES MACOSX_PACKAGE_LOCATION translations)
    set_source_files_properties(
        "${qBittorrent_SOURCE_DIR}/dist/mac/qt.conf"
        "${qBittorrent_SOURCE_DIR}/dist/mac/qBitTorrentDocument.icns"
		"${qBittorrent_SOURCE_DIR}/dist/mac/qBitTorrentIncompleteData.icns"
        "${qBittorrent_SOURCE_DIR}/dist/mac/qbittorrent_mac.icns"
            PROPERTIES
                MACOSX_PACKAGE_LOCATION Resources
    )
    # Generate lproj folders for the translations
    foreach(TS_FILE IN LISTS QBT_TS_FILES)
        string(FIND "${TS_FILE}" "_" POS)
        math(EXPR START "${POS} + 1")
        string(SUBSTRING "${TS_FILE}" ${START} -1 LPROJ_FOLDER)
        string(REPLACE ".ts" ".lproj" LPROJ_FOLDER "${LPROJ_FOLDER}")
        # @ is not valid as a language code for a lproj folder on MacOS
        string(REPLACE "@" "-" LPROJ_FOLDER "${LPROJ_FOLDER}")
        add_custom_command(TARGET qbt_app POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E make_directory
            "$<TARGET_FILE_DIR:qbt_app>/../Resources/${LPROJ_FOLDER}"
        )
    endforeach()
    # provide variables for substitution in dist/mac/Info.plist
    get_target_property(EXECUTABLE_NAME qbt_app OUTPUT_NAME)
    # This variable name should be changed once qmake is no longer used. Refer to the discussion in PR #14813
    set(MACOSX_DEPLOYMENT_TARGET ${CMAKE_OSX_DEPLOYMENT_TARGET})
    if (MACOS_NATIVE_UI)
        # The native UI ships as Quiltbit, with its own version and identity.
        # These never change the QBT_VERSION_* macros: the peer ID and user
        # agent stay qBittorrent's for private-tracker whitelists.
        # A release is like 0.1.0, a beta like 0.2.0-beta.1, and the code after
        # a release like 0.2.0-dev (see "Versions" in doc/building.md).
        set(QUILTBIT_VERSION 0.1.0)
        # Raised with every beta and release, and never reset. Only in the log
        # and in exported configurations; the About window leaves it out.
        set(QUILTBIT_BUILD_NUMBER 2)
        # Test builds take another identifier, so that their launch agent and
        # settings never mix with those of the installed app.
        set(QUILTBIT_BUNDLE_ID "io.github.svbmwjwj.quiltbit" CACHE STRING "Bundle identifier of the Quiltbit app")
        set_target_properties(qbt_app PROPERTIES
            MACOSX_BUNDLE ON
            MACOSX_BUNDLE_BUNDLE_NAME "Quiltbit"
            MACOSX_BUNDLE_INFO_PLIST ${qBittorrent_SOURCE_DIR}/dist/mac/quiltbit/Info.plist
        )
    else()
        set_target_properties(qbt_app PROPERTIES
            MACOSX_BUNDLE ON
            MACOSX_BUNDLE_BUNDLE_NAME "qBittorrent"
            MACOSX_BUNDLE_INFO_PLIST ${qBittorrent_SOURCE_DIR}/dist/mac/Info.plist
        )
    endif()
    target_sources(qbt_app PRIVATE
        ${QT_TRANSLATIONS}
        ${qBittorrent_SOURCE_DIR}/dist/mac/qt.conf
    )
    if (NOT MACOS_NATIVE_UI)
        # Quiltbit has its own app and document icons, in Assets.car (see below).
        target_sources(qbt_app PRIVATE
            ${qBittorrent_SOURCE_DIR}/dist/mac/qbittorrent_mac.icns
            ${qBittorrent_SOURCE_DIR}/dist/mac/qBitTorrentDocument.icns
            ${qBittorrent_SOURCE_DIR}/dist/mac/qBitTorrentIncompleteData.icns
        )
    endif()
elseif (CMAKE_SYSTEM_NAME STREQUAL "Windows")
    set_target_properties(qbt_app PROPERTIES WIN32_EXECUTABLE ON)
    if (MINGW)
        target_sources(qbt_app PRIVATE ${qBittorrent_SOURCE_DIR}/src/qbittorrent_mingw.rc)
    else()
        target_sources(qbt_app PRIVATE ${qBittorrent_SOURCE_DIR}/src/qbittorrent.rc)
    endif()
    target_sources(qbt_app PRIVATE ${qBittorrent_SOURCE_DIR}/src/qbittorrent.exe.manifest)
endif()

# Additional feature dependent configuration
# -----------------------------------------------------------------------------
# -----------------------------------------------------------------------------
if (GUI)
    target_link_libraries(qbt_app PRIVATE qbt_gui)
    if ((CMAKE_SYSTEM_NAME STREQUAL "Windows") OR (CMAKE_SYSTEM_NAME STREQUAL "Darwin"))
        qt_import_plugins(qbt_app INCLUDE Qt::QSvgIconPlugin Qt::QSvgPlugin)
    endif()
endif()

if (MACOS_NATIVE_UI)
    target_link_libraries(qbt_app PRIVATE qbt_macos_bridge qbt_macos_ui)
    # swiftc would be picked as the linker and choke on C++ flags.
    set_target_properties(qbt_app PROPERTIES LINKER_LANGUAGE CXX)

    # Copies the compiled translations into the bundle. A separate target with
    # a stamp, so a change to the catalog alone reaches the bundle: a
    # POST_BUILD step would run only when qbt_app relinks.
    set(QBT_MACOS_STRINGS_OUTPUT "${qBittorrent_BINARY_DIR}/src/macos/strings/zh-Hans.lproj/Localizable.strings")
    set(QBT_MACOS_STRINGS_STAMP "${qBittorrent_BINARY_DIR}/src/macos/strings-bundle.stamp")
    add_custom_command(
        OUTPUT "${QBT_MACOS_STRINGS_STAMP}"
        COMMAND ${CMAKE_COMMAND} -E copy_directory
            "${qBittorrent_BINARY_DIR}/src/macos/strings"
            "$<TARGET_FILE_DIR:qbt_app>/../Resources"
        COMMAND ${CMAKE_COMMAND} -E touch "${QBT_MACOS_STRINGS_STAMP}"
        DEPENDS "${QBT_MACOS_STRINGS_OUTPUT}"
        VERBATIM
    )
    add_custom_target(qbt_app_strings ALL DEPENDS "${QBT_MACOS_STRINGS_STAMP}")
    add_dependencies(qbt_app_strings qbt_app qbt_macos_strings)

    # Compile the layered Icon Composer icon (Liquid Glass, dark and tinted
    # variants). The Qt GUI build keeps using the flat .icns.
    set(QBT_APP_ICON_DIR "${qBittorrent_BINARY_DIR}/app-icon")
    set(QBT_APP_ICON_SOURCE "${qBittorrent_SOURCE_DIR}/dist/mac/AppIcon.icon")
    # The named colors (AccentColor, UploadColor, CompletedColor) go into the
    # same Assets.car.
    set(QBT_APP_ASSETS_SOURCE "${qBittorrent_SOURCE_DIR}/src/macos/resources/Assets.xcassets")
    # So do the fills of the document icons, which macOS draws on its own page
    # shape (UTTypeIcons in dist/mac/quiltbit/Info.plist).
    set(QBT_DOCUMENT_ICONS_SOURCE "${qBittorrent_SOURCE_DIR}/dist/mac/document-icons/document-icons.xcassets")
    file(GLOB_RECURSE QBT_DOCUMENT_ICONS_FILES CONFIGURE_DEPENDS "${QBT_DOCUMENT_ICONS_SOURCE}/*")
    add_custom_command(
        OUTPUT "${QBT_APP_ICON_DIR}/Assets.car" "${QBT_APP_ICON_DIR}/AppIcon.icns"
        COMMAND ${CMAKE_COMMAND} -E make_directory "${QBT_APP_ICON_DIR}"
        COMMAND xcrun actool "${QBT_APP_ICON_SOURCE}" "${QBT_APP_ASSETS_SOURCE}" "${QBT_DOCUMENT_ICONS_SOURCE}"
            --compile "${QBT_APP_ICON_DIR}" --platform macosx
            --minimum-deployment-target ${CMAKE_OSX_DEPLOYMENT_TARGET}
            --app-icon AppIcon
            --output-partial-info-plist "${QBT_APP_ICON_DIR}/partial-info.plist"
        DEPENDS "${QBT_APP_ICON_SOURCE}/icon.json"
            "${QBT_APP_ICON_SOURCE}/Assets/background.svg"
            "${QBT_APP_ICON_SOURCE}/Assets/glow.svg"
            "${QBT_APP_ICON_SOURCE}/Assets/tiles.svg"
            "${QBT_APP_ASSETS_SOURCE}/AccentColor.colorset/Contents.json"
            "${QBT_APP_ASSETS_SOURCE}/UploadColor.colorset/Contents.json"
            "${QBT_APP_ASSETS_SOURCE}/CompletedColor.colorset/Contents.json"
            ${QBT_DOCUMENT_ICONS_FILES}
        VERBATIM
    )
    # A separate target, so the bundle is patched on every build: CMake
    # rewrites Info.plist without relinking, which a POST_BUILD step would miss.
    add_custom_target(qbt_app_icon ALL
        DEPENDS "${QBT_APP_ICON_DIR}/Assets.car"
        COMMAND ${CMAKE_COMMAND} -E copy
            "${QBT_APP_ICON_DIR}/Assets.car" "${QBT_APP_ICON_DIR}/AppIcon.icns"
            "$<TARGET_FILE_DIR:qbt_app>/../Resources"
        # CFBundleIconName selects the asset on macOS 26; the .icns is the fallback.
        COMMAND plutil -replace CFBundleIconFile -string AppIcon
            "$<TARGET_FILE_DIR:qbt_app>/../Info.plist"
        COMMAND plutil -replace CFBundleIconName -string AppIcon
            "$<TARGET_FILE_DIR:qbt_app>/../Info.plist"
        VERBATIM
    )
    add_dependencies(qbt_app_icon qbt_app)

    # The background core is a copy of the app's executable named
    # QuiltbitCore, which runs the core without a user interface (see main.cpp).
    # The broker's launchd job is registered by the app with SMAppService.
    set(QBT_BROKER_PLIST "${qBittorrent_BINARY_DIR}/launch-agents/${QUILTBIT_BUNDLE_ID}.broker.plist")
    configure_file("${qBittorrent_SOURCE_DIR}/dist/mac/quiltbit/broker.plist.in" "${QBT_BROKER_PLIST}" @ONLY)
    add_custom_target(qbt_app_helpers ALL
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:qbt_app>" "$<TARGET_FILE_DIR:qbt_app>/QuiltbitCore"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:qbt_macos_broker>" "$<TARGET_FILE_DIR:qbt_app>"
        COMMAND ${CMAKE_COMMAND} -E make_directory "$<TARGET_FILE_DIR:qbt_app>/../Library/LaunchAgents"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "${QBT_BROKER_PLIST}" "$<TARGET_FILE_DIR:qbt_app>/../Library/LaunchAgents"
        VERBATIM
    )
    add_dependencies(qbt_app_helpers qbt_app qbt_macos_broker)

    # Signs the finished bundle, ad hoc: the linker signed only the
    # executable, before the steps above added files to the bundle, and the
    # system refuses to register the broker of a bundle whose seal is broken.
    # Packaging signs again after macdeployqt.
    add_custom_target(qbt_app_sign ALL
        COMMAND codesign --force --deep --sign - "$<TARGET_BUNDLE_DIR:qbt_app>"
        VERBATIM
    )
    add_dependencies(qbt_app_sign qbt_app_helpers qbt_app_icon qbt_app_strings)
endif()

if (STACKTRACE)
    target_compile_definitions(qbt_app PRIVATE STACKTRACE)

    target_sources(qbt_app PRIVATE
        stacktrace.h
        stacktrace.cpp
    )

    if (CMAKE_SYSTEM_NAME STREQUAL "Darwin")
        target_compile_definitions(qbt_app PRIVATE BOOST_STACKTRACE_GNU_SOURCE_NOT_REQUIRED)
        target_link_options(qbt_app PUBLIC -rdynamic)
    elseif (CMAKE_SYSTEM_NAME STREQUAL "Linux")
        target_link_libraries(qbt_app PUBLIC ${CMAKE_DL_LIBS})
        target_link_options(qbt_app PUBLIC -rdynamic)
    elseif (CMAKE_SYSTEM_NAME STREQUAL "Windows")
        if (MSVC)
            target_compile_options(qbt_app PRIVATE /Zi)
            target_link_options(qbt_app PUBLIC
                /DEBUG
                /PDBALTPATH:$<TARGET_PDB_FILE_NAME:qbt_app>
            )
        else()
            target_link_options(qbt_app PUBLIC LINKER:--export-dynamic)

            if (CMAKE_SIZEOF_VOID_P EQUAL 4)
                target_compile_options(qbt_app PRIVATE -fno-omit-frame-pointer)
            endif()
        endif()
    endif()
endif()

if (WEBUI)
    target_sources(qbt_app PRIVATE
        ${QBT_WEBUI_QM_FILES}
        ${qBittorrent_BINARY_DIR}/src/webui/www/translations/webui_translations.qrc # yes, it's supposed to be "*_BINARY_DIR"
    )
    target_link_libraries(qbt_app PRIVATE qbt_webui)
endif()

# Installation
# -----------------------------------------------------------------------------
# -----------------------------------------------------------------------------
install(TARGETS qbt_app
    RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR}
    BUNDLE  DESTINATION .
    COMPONENT runtime
)

if (MSVC)
    install(FILES $<TARGET_PDB_FILE:qbt_app>
        DESTINATION ${CMAKE_INSTALL_BINDIR}
        OPTIONAL
    )
endif()

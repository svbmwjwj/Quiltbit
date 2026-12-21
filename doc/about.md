# About Quiltbit

## Why it exists

Quiltbit did not start out as an app of its own. I wanted to contribute a native macOS interface to qBittorrent, and opened [a pull request](https://github.com/qbittorrent/qBittorrent/pull/25263) for it.

A maintainer replied that it was unlikely to be accepted there, and suggested that I develop my own fork. So I did, and that fork became Quiltbit.

## Highlights

- Public and private trackers: BT mode takes every torrent and magnet link, and private torrents still follow private-tracker rules. PT mode takes only private torrents and keeps DHT, PeX and local peer discovery off.
- At home on the Mac: light and dark mode, Quick Look, notifications, and speeds on the Dock icon and in the menu bar.
- Careful with drives: torrents stop when their drive is ejected, and downloads pause before it fills up. Both go on by themselves once the drive is back or has room.
- Tracker statistics: what each tracker moved, day by day.
- Languages: English and Simplified Chinese.

## Changes to qBittorrent

Quiltbit is a modified version of qBittorrent, based on its release 5.2.4 (commit `a1e4649cb8ae581925acc161dbab5cbc6584c542`). The changes were made by the Quiltbit author in 2026.

- New: `src/macos` (the interface, its bridge to the core, and the background services) and most of `dist/mac` (packaging).
- Changed in `src/app`: `CMakeLists.txt`, `application.cpp`, `application.h`, `main.cpp`.
- Changed in `src/base`: `CMakeLists.txt`, `preferences.cpp`, `profile_p.cpp`, `utils/fs.cpp`, and in `bittorrent` the files `bencoderesumedatastorage.cpp`, `bencoderesumedatastorage.h`, `sessionimpl.cpp`, `sessionimpl.h` and `torrentimpl.cpp`.
- Changed elsewhere: `src/webui/webapplication.cpp`, `CMakeLists.txt`, `src/CMakeLists.txt` and `dist/CMakeLists.txt`.
- Removed: packaging for Windows and Linux, the manual pages, the changelog, and qBittorrent's own project and tooling files.

To see every change to the core, compare `src/app`, `src/base` and `src/webui` with [that release](https://github.com/qbittorrent/qBittorrent/tree/release-5.2.4).

## Acknowledgements

Quiltbit would not exist without [qBittorrent](https://www.qbittorrent.org) and [libtorrent](https://github.com/arvidn/libtorrent). It is an independent project, not affiliated with or supported by the qBittorrent team, so please report its problems here and not there.

## License

Quiltbit source code is licensed under the GNU General Public License, version 2 or any later version (GPLv2+), and binary distributions under GPLv3+, in both cases with the OpenSSL linking exception; see [COPYING](../COPYING).

Qt is used under the GNU Lesser General Public License, version 3 (LGPLv3), and shipped as dynamic frameworks inside the application bundle; its source is available from [download.qt.io/official_releases/qt](https://download.qt.io/official_releases/qt/).

The free [IP to Country Lite database](https://db-ip.com/db/download/ip-to-country-lite) by [DB-IP](https://db-ip.com/) is used for resolving the countries of peers. The database is licensed under the [Creative Commons Attribution 4.0 International License](https://creativecommons.org/licenses/by/4.0/).

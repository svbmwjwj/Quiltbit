# Contributing to Quiltbit

Thanks for helping. Quiltbit is a small project maintained in spare time, so replies may take a while.

## Reporting a bug

Open an issue at [github.com/svbmwjwj/Quiltbit/issues](https://github.com/svbmwjwj/Quiltbit/issues) and include:

- the Quiltbit version (Quiltbit > About Quiltbit) and your macOS version;
- whether you use PT mode or BT mode (Settings > General > Torrents);
- the steps to reproduce, what you expected, and what happened instead;
- the relevant lines of the log, from `~/Library/Application Support/Quiltbit/logs/qbittorrent.log`, with tracker URLs, passkeys and IP addresses removed.

Report security issues privately, as described in [SECURITY.md](SECURITY.md), not in a public issue.

Quiltbit is built on the qBittorrent core with only small changes for the macOS app and PT mode. If a problem also happens in qBittorrent itself, report it to [qBittorrent](https://github.com/qbittorrent/qBittorrent/issues) as well.

## Suggesting a feature

Open an issue that describes the problem you want solved before writing code. Quiltbit is a native macOS client for private and public trackers; features that weaken private-tracker rules in PT mode will not be accepted.

## Opening a pull request

- Build and test with the steps in [Building Quiltbit](../doc/building.md). Use `dist/mac/build-release.sh --test 1` with `--profile=<folder>` so the test copy does not touch your installed app or data.
- Keep each pull request to one change, and describe what you tested.
- The macOS app lives in `src/macos` (SwiftUI in `src/macos/ui`, the bridge to the core in `src/macos/bridge`) and its packaging in `dist/mac`. Changes to the shared core under `src/base` are best sent to qBittorrent first, so the two stay close.
- C++ code follows qBittorrent's [coding guidelines](../doc/coding-guidelines.md); Swift code follows the style of the surrounding files.
- By submitting a pull request you agree to license your change under the project's licenses (see [COPYING](../COPYING)).

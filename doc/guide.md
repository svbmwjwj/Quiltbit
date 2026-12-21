# Using Quiltbit

## Install

Quiltbit needs a Mac with Apple silicon and macOS 14.4 or later. It is tested on macOS 27 only so far.

1. Download the disk image from [Releases](https://github.com/svbmwjwj/Quiltbit/releases), open it, and drag Quiltbit into Applications.
2. Open Quiltbit once and dismiss the warning: it is not notarized by Apple, so macOS blocks it the first time.
3. Open System Settings > Privacy & Security, scroll down to Security, click Open Anyway, and confirm.

## Check a download

Releases are built on GitHub from the code in this repository. To check that yours is one of them, use the [GitHub CLI](https://cli.github.com):

```sh
gh attestation verify Quiltbit-*.dmg --repo svbmwjwj/Quiltbit
```

## BT mode and PT mode

Choose the mode under Settings > General > Torrents. Restart Quiltbit after switching for the PeX setting to take effect.

| | BT mode (default) | PT mode |
| --- | --- | --- |
| Private torrents | Yes | Yes |
| Public torrents, magnet links | Yes | No |
| DHT, PeX, local peer discovery | On, for public torrents only | Off |
| Anonymous mode | Off | Off |

Switching to PT mode stops public torrents and hides them until you return to BT mode.

## Quitting and seeding

Quiltbit can keep seeding after you quit it, in a background process. macOS has to allow this: System Settings > General > Login Items & Extensions > Allow in the Background.

- Allowed: Quit Quiltbit closes the app only. To stop seeding too, choose Quit Quiltbit Completely in the menu bar item, or hold Option in the Quiltbit menu.
- Not allowed: torrents stop when you quit.

## Where data lives

- Settings: `~/Library/Preferences/Quiltbit`
- Torrents, logs and statistics: `~/Library/Application Support/Quiltbit`

# Quiltbit Design

The visual rules of Quiltbit's native macOS interface, the SwiftUI and AppKit code in `src/macos/ui`. The Qt interface and the WebUI are out of scope.

Each rule names the code that carries it.

## Principles

- Native first: system controls, system text styles, system semantic colors and SF Symbols; custom drawing only where the system has nothing.
- One brand color: the accent color is the only brand color in controls; everything else is a system color, so dark mode and Increase Contrast work without extra code.
- Colors from the icon: the few custom colors are taken from the warm gradient of the app icon, and each has a fixed scope.
- Color carries status in the progress column: the transfer list shows a torrent's state by the color of its progress number alone, without an icon or a status word. The full status text is one hover away, in the tooltip.
- Text or icon elsewhere: outside the progress column, errors and warnings keep an icon or a word next to the color, for example in the details panel, sheets and settings.
- Calm lists: a list shows one style per column; a cell does not switch between a bar and a number, or between one and two decimal places, from row to row.
- Density follows the system: list row heights follow the system's "Sidebar icon size"; the app has no density setting of its own.

## Color

### Tokens

| Token | Light | Dark | Code | Scope |
| --- | --- | --- | --- | --- |
| Accent | `#D4561E` | `#E8603C` | `Color.accentColor` | Controls, selection, downloads |
| Accent text | `#C04A16` | `#E8603C` | `Color.accentText` (new) | Downloading progress numbers |
| Upload | `#6B6FA8` | `#9A9FD6` | `Color.upload` | Upload speed, upload badge |
| Completed | `#6F8F3E` | `#A3BF7A` | `Color.completed` | Seeding, as a fill |
| Completed text | `#5A7530` | `#A3BF7A` | `Color.completedText` (new) | Seeding progress numbers |
| Error | system | system | `Color.red` | Errors |
| Warning | system | system | `Color.yellow` | Warnings with an icon |
| Neutrals | system | system | `.primary`, `.secondary` and so on | Text, backgrounds, separators |

All custom colors are color sets in `src/macos/resources/Assets.xcassets`, with an "Any" and a "Dark" appearance; Swift names for them live in `src/macos/ui/style/Palette.swift`. Views never write a hex value.

Contrast, computed with the WCAG 2 relative-luminance formula on white `#FFFFFF`, the light window gray `#ECECEC` and the dark background `#1E1E1E`:

| Color | On white | On `#ECECEC` | On `#1E1E1E` |
| --- | --- | --- | --- |
| `#D4561E` | 4.08 | 3.45 | 4.09 |
| `#C04A16` | 4.96 | 4.20 | 3.36 |
| `#6F8F3E` | 3.70 | 3.13 | 4.51 |
| `#5A7530` | 5.22 | 4.42 | 3.20 |
| `#6B6FA8` | 4.70 | 3.98 | 3.55 |
| `#E8603C` | 3.40 | 2.88 | 4.90 |
| `#A3BF7A` | 2.04 | 1.73 | 8.18 |
| `#9A9FD6` | 2.53 | 2.14 | 6.60 |

### Brand gradient

- Steps: `#FAC76C → #F7A25C → #F2724B → #EA4B34 → #DF3628`, as in `dist/mac/AppIcon.icon`.
- Scope: the app icon, the About window and empty-state artwork only; never in controls or text.
- Why: the yellow end has a contrast of about 1.3 on light backgrounds, and the red end reads as an error.
- Brand dark: `#211F1F`, the dark icon's background, for brand surfaces only, never a window background.

### Accent

- Values: light `#D4561E`, the gradient's middle darkened; dark `#E8603C`.
- Scope: selection, default buttons, switches, focus rings, links, the download badge on the Dock tile, the active alternative-speed tortoise, folder icons in file trees.
- Code: the `AccentColor` color set, named by `NSAccentColorName` in `Info.plist`; views write `Color.accentColor` (AppKit: `NSColor.controlAccentColor`).
- System setting: the accent applies when System Settings > Appearance > Accent color is Multicolor, the default; another choice there replaces it in controls.

### Upload

- Values: mist purple, light `#6B6FA8`, dark `#9A9FD6`.
- Scope: the upload badge on the Dock tile, and upload series in future speed charts.
- Not for seeding state: the seeding progress number uses the completed color, because a cool color clashes with the warm theme.
- Code: the `UploadColor` color set, `Color.upload`.

### Completed

- Values: olive green, light `#6F8F3E`, dark `#A3BF7A`.
- Scope: torrents that are seeding. As text this is the completed text color below; the fill value stays for non-text marks.
- Not the system green: its saturation fights the warm accent. The system green stays for success messages, such as "Applied" in settings, and for a working tracker in the details panel.
- Code: the `CompletedColor` color set, `Color.completed`.

### Text variants

The accent and completed colors are dark enough on dark backgrounds, but too light for small text on a light background. Text in these colors uses a variant one step darker in light mode:

- Accent text: light `#C04A16`, dark `#E8603C`.
- Completed text: light `#5A7530`, dark `#A3BF7A`.
- Code: new color sets `AccentTextColor` and `CompletedTextColor`, with `Color.accentText` and `Color.completedText` in `Palette.swift`.
- Fixed colors: the text variants are the brand values; they do not follow another accent color chosen in System Settings, so the progress column keeps one meaning for orange.

### Status colors

- Error: `Color.red` for error icons, error text and errored progress numbers.
- Warning: `Color.yellow`, only on an icon (yellow text is unreadable on white, contrast about 1.5). The system orange is not a warning color, because it is too close to the accent.
- Waiting or stopped: `.secondary`.
- Success: `Color.green`, for confirmation messages only.

### Neutrals

Text, window, list, bar and separator colors are the system's: `.primary`, `.secondary`, `.tertiary`, `.quaternary`, `.bar`, `Divider()`. The app defines no gray scale of its own.

## Progress column

The transfer list's progress column shows a number only, colored by state. This replaces an earlier bar with "100%" text, and before it a gray bar with a red status icon.

### Number

- Unfinished: one decimal place, such as `42.5%` (`Format.percent`).
- Finished: `100%`, no decimals.
- Moving: the move's progress from `torrent.move`, not the download progress; `0.0%` while waiting in the move queue.
- Alignment: trailing, with monospaced digits (`NumberText`).

### Color by state

The first matching row wins.

| State | Color |
| --- | --- |
| Row selected | White |
| Torrent error, or a tracker answered with an error | `Color.red` |
| Checking, or moving | `.primary` |
| Stopped, finished or not; queued | `.secondary` |
| Downloading, including metadata, forced and stalled | `Color.accentText` |
| Seeding, including forced and stalled | `Color.completedText` |

- Order matters: `TorrentState.isDownloading` and `isUploading` (`src/macos/services/CoreTorrents.swift:158`) also count stopped and queued states, so stopped and queued are tested first.
- Finished but stopped and unfinished stopped share the gray: the number, `100%` or less, tells them apart.
- Not shown in this column: a tracker that cannot be reached, a drive that is disconnected or low on space. The tooltip and the hidden status column still say so.
- Selected rows: all text in a selected row is white, so no colored number sits on the orange selection. SwiftUI reports a selected row through `backgroundProminence == .increased`.

### Status text

- Status column: hidden by default (`.defaultVisibility(.hidden)`); the column header's context menu shows it again.
- Tooltip: hovering the progress cell shows the full status text and a tracker's error message verbatim.
- Moving: the status says only "Moving", or "Waiting to move (n ahead)" in the move queue; the progress, speed and ETA columns show the move's progress, speed (without an arrow) and time left, in their usual colors.

## Typography

Only the system's text styles, at the system's size; no custom point sizes (`src/macos/ui/style/Metrics.swift`).

- Body: content, list rows, values. Table text stays body at every density.
- Body monospaced: info hashes and other identifiers (`.body.monospaced()`).
- Monospaced digits: every changing number in a list or bar, such as sizes, speeds and percentages (`.monospacedDigit()`), so columns do not jitter.
- Callout: bars, and the second and third lines of a list row.
- Headline: a heading inside a pane or sheet.
- Caption: small labels inside dense artwork only.
- Menu bar item: `NSFont.monospacedDigitSystemFont` at the small system size.

## Spacing and density

### Fixed spacing

From `Metrics` (`src/macos/ui/style/Metrics.swift`); these never change with density.

- `margin`, 20: between a sheet, dialog, form or the statistics page and its content.
- `paneInset`, 12: inside dense panes, such as the details card, and between the floating details and the edges of the transfer list.
- `barHeight` and `barInset`, 28 and 8: every bar at the edge of a page, list or table, through `barStyle()` (callout text, small controls).
- `floatingBarHeight`, `floatingBarWidthShare`, `floatingBarMinWidth` and `floatingBarBottomInset`, 64, 0.8, 560 and 21: the floating control bar and its card, four fifths of the transfer list's width and centered as Music's player bar, and 64 pt high (the user asked for taller than Music's 48), 21 pt above the window's edge, a third of its height as Music's, never narrower than its content needs nor wider than the list less 12 on each side; the bar is a capsule, and the card's corners have the same radius, 32.
- Stack spacing: 0 between stacked regions, 4 or 6 inside a cell or a short group, 8 between items in a row, 12 between groups in a pane.
- Indent: 16 per level in a file tree.

### Density

From `Density` (`src/macos/ui/style/Density.swift`), following "Sidebar icon size".

| System size | Row height | Cell min height | Multiline row padding |
| --- | --- | --- | --- |
| Small | 24 | 16 | 0 |
| Medium | 32 | 24 | 4 |
| Large | 40 | 32 | 8 |

- Apply: `densityRoot()` once per window; `densityRow()` on a cell of every table; `densityMultilineRow()` on list rows of two or more lines.
- Follows density: the transfer list, the details panel's file, peer and tracker lists, the statistics table, and the file list of the add-torrent dialog.
- Fixed: toolbars, bars, the floating control bar, the details General tab, settings forms and sheets.

## Layout

- Main window: one toolbar across the whole window, with the window buttons at its leading end and no title (the window keeps one for the Window menu, Mission Control and accessibility); below it the transfer list across the whole width, with the details floating over its bottom edge (see "Floating details"); no sidebar and no status bar; at least 760 × 420 pt. The window has no full size content view, so nothing is drawn under the toolbar.
- No sidebar: the filters the Qt UI keeps in its side panel are in the toolbar's filter menu (see "Filter menu"), as Music filters its library from a menu beside its search.
- Pages: only View > Transfers (⌘1) and Statistics (⌘2) switch them; there is no switcher in the toolbar or the bottom bars. The statistics page has an empty toolbar, so the window's top bar keeps its height.
- Bars: a bar is opaque (`.background(.bar)`) so rows do not show through, and uses `barStyle()`; the floating control bar is the one exception.
- Empty states: `ContentUnavailableView` with a title and an SF Symbol, such as "No Trackers" with `server.rack`.
- Settings window: tabs in the toolbar (`NSTabViewController`, toolbar style), one grouped `Form` per tab, fixed width; tab icons as in "Icons".
- Toolbar: customizable; by default only the filter menu and, as a group of its own, the always open name filter; everything else hidden with `.defaultCustomization(.hidden)`, Add Torrent Link (`plus`), Add Torrent File and the queue buttons included; adding links and files stays in the File menu (⇧⌘O for links) and in dropping files on the window.
- Name filter: a search field always open, 200 pt wide, last in the toolbar after the filter menu, as Music has its search beside its filter button; it filters the list by name as the user types (`src/macos/ui/FilterToolbarField.swift`). The filter menu and every filter field use one word: "Filter", in Chinese 筛选.

## Floating details

The details float over the bottom of the transfer list, as the player bar of Apple Music: a bar, which opens a page into a card above it. They replace the docked details panel and the status bar (`src/macos/ui/details/FloatingDetails.swift`, `DetailsBar.swift`).

### Bar

- Name: the control bar, 控制栏, in every text the user sees (menus, sheets, settings); never "bottom bar", 底栏, or "status bar".
- Layout: the summary at the leading end takes the width the buttons leave; the buttons sit together at the trailing end.
- Leading: one torrent selected, its name and its progress number in the progress column's color; several, their count and total size; none, the number of torrents; while torrents load, "Loading torrents…".
- Start or Stop: one button for the selected torrents, as Music's play and pause: Stop (`stop.fill`) while any of them runs, which stops them all; Start (`play.fill`) once all are stopped; dim while none is selected. It leads the trailing buttons, 13 pt apart from the pages, wider than between two icons, as the divider before the connection.
- Icon sizes: an exception to the text styles, the bar's icons are drawn as large against it as Music's, measured in pixels on its player bar: the trailing icons at 16 pt (16 to 18 high, as Music's 11 to 16, with 120 to 163 pt² of ink), their centers 34 pt apart; among them, filled Start and Stop carry as much ink: Start at 18 pt (drawn 14.75 × 15, 134 pt², Music's play 14 × 16.5), Stop at 14 pt (11 × 11.75, 128 pt²). Weights as Music's heavy strokes: semibold.
- Ends: the summary's text starts half the bar's height (32 pt) from the leading end, where the capsule's rounded end meets its straight edge (the user found 16.5 pt too close); the last icon ends 16.5 pt from the trailing end, near Music's 14 pt on its 48.5 pt bar.
- Bright and dim: as in Music, a button that can act is drawn in `Color.primary`, black as Music's even while the window is inactive, and one that cannot in `.tertiary`; Start or Stop while no torrent is selected, and the page buttons while not exactly one torrent is selected.
- Trailing: after Start or Stop, Details (`info.circle`, the details page last shown, General at first) and Files (`folder`, the most used page), then a divider, the connection (the `network` globe while peers can connect, `network.slash` while they cannot, both in primary as the other icons; the tooltip says which) and the alternative-speed tortoise (primary; when on, accent on a `.quaternary` capsule, as Music's shuffle when on).
- No total speeds: the transfer list shows each torrent's, and the Dock tile and the menu bar item the totals.
- Customizable: the bar's context menu has Customize Control Bar…, a sheet modeled on the system's Customize Toolbar: the bar at its top is edited by dragging items into it from a palette, within it and out of it; Restore Defaults, at the bottom left beside Done, puts back the default set, and Done closes it (`src/macos/ui/details/DetailsBarCustomization.swift`). The items are the default ones above, the toolbar's hidden actions (Force Recheck, Force Reannounce, Show in Finder, Remove, the queue buttons while the queue is on, Settings), a space and a separator; the summary is not an item and always stays. Stored as `DetailsBar/Items` in the user defaults (`DetailsBarItem.swift`).
- Material: from macOS 26 the regular Liquid Glass with no added shadow, as Music's player bar, through which the rows show faintly (black text behind Music's bar measures #CD). Before macOS 26, the regular material with a separator border and a light shadow.

### Card

- Hidden at first: selecting a torrent does not open the card; only Details or Files in the bar, Show Details in the context menu or View > Show Details (⌥⌘I) do, and it stays open or closed as left, across launches.
- Open: Details or Files opens the card on that page, clicking it again or View > Hide Details (⌥⌘I) closes it; the button of the open page sits on a `.quaternary` capsule.
- Pages: a segmented control at the card's top switches General, Trackers, Peers and Files.
- Only for one torrent: with none or several selected the card closes, and opens again when one is selected, as long as the details are shown.
- Look: one glass shape with the bar, corner radius 32 as the bar's capsule; before macOS 26, the regular material with a separator border and a light shadow.
- Rows: the lists on the card have no background and no alternating stripes, only the system's separators, so that the glass shows through in light and dark mode.
- Height: dragged at the top edge, 120 pt at least, and at most what leaves the list 120 pt; remembered.
- Expand: a button at the trailing end of the segmented control (`chevron.up`, then `chevron.down`, as the card folds up and down) makes the card fill the transfer list above the bar, for more room; remembered.
- List: the bar and card sit in the list's bottom safe area inset, so the rows scroll under them and the last row can scroll above them; when the card opens or grows, the list scrolls the selected row back into sight.

## Filter menu

The toolbar's filter menu, beside the name filter, filters and sorts the transfer list, as Music's filter menu does its library (`src/macos/ui/filter/FilterMenu.swift`).

- Items: plain text with a checkmark, no symbols, as in Music; each filter names its torrent count in parentheses, such as "Seeding (12)".
- Top level: every status filter, All first; then the submenus Categories, Tags and Trackers; then Sort By. Music's "View Options" has no counterpart.
- Categories: All, Uncategorized, each category, then Manage Categories…. Tags: All, Untagged, each tag, then Manage Tags…. Trackers: All, Tracker Error, Unreachable, Trackerless, then each tracker host.
- One filter at a time: choosing any item replaces the filter chosen before, in whichever list it was; filters do not combine yet. The name filter applies on top.
- Sort By: Name, Size, Progress, Status, Ratio, Added On, Category and Tracker, then Ascending and Descending; the same sort as the table's headers, so either changes the other.
- Icon: `line.3.horizontal.decrease`, `line.3.horizontal.decrease.circle.fill` while a filter hides torrents.
- Tracker errors: while a tracker answers any torrent with an error, such as an unregistered torrent, the icon carries a red dot (`systemRed`, 6 pt, cut out of the symbol at its top trailing corner) and the tooltip says where to find them, so the user sees it without opening the menu (`FilterMenuIcon.swift`).

### Manage sheets

Manage Categories… and Manage Tags… open sheets in place of the context menus of the Qt UI's side panel.

- Layout: a headline, a bordered list with alternating rows and the torrent count as `.badge`, then + and − under its leading edge as in the system's settings, and Done.
- Categories: each row shows the name and, on a callout line in secondary, the folder; Edit… and Show in Finder at the trailing end of the button row and in the row's context menu; double-click edits. Editing opens the same category editor as File > New Category… (⇧⌘N), so the folder, for example on an external drive, is one menu and one sheet away.
- Tags: + creates tags, − removes the selected one from every torrent; tags have no edit, as in the core.
- Delete removes the selected category or tag, as −.

## Icons

SF Symbols only, rendered monochrome in the surrounding text color unless a rule here gives a color.

- Filters: none; the filter menu's items are text, as in Music.
- Toolbar: `plus` (Add Torrent Link), `doc.badge.plus`, `line.3.horizontal.decrease` (`line.3.horizontal.decrease.circle.fill` while filtered, with a red dot while a tracker reports an error), `play.fill`, `stop.fill`, `gearshape`, `tortoise` and `tortoise.fill`, `arrow.up.to.line`, `arrow.up`, `arrow.down`, `arrow.down.to.line`.
- Settings tabs: `gearshape`, `arrow.down.circle`, `network`, `arrow.up.circle`, `puzzlepiece.extension`.
- Control bar: `play.fill` and `stop.fill` (`playpause.fill` for the item in Customize Control Bar); `magnifyingglass` for Show in Finder, as Safari's downloads, since `folder` is the Files page's; the pages `info.circle`, `server.rack`, `person.2` and `folder`, all 18 to 20 pt high at the large scale; `network` or `network.slash` for incoming connections; the tortoise for alternative speeds (accent when on).
- Problems: `exclamationmark.circle.fill` for an error, `exclamationmark.triangle.fill` for a warning, `xmark.octagon.fill` for a tracker error, `externaldrive.badge.xmark` and `externaldrive.badge.exclamationmark` for drives.
- Files: `folder` in the accent color and `doc` in secondary, in file trees.
- State in place: a toggle's on state may switch to the filled variant, as the tortoise does.

## Lists and tables

- Sorting: clicking a header sorts ascending, again descending; no third state. The filter menu's Sort By sets the same sort.
- Long text: names and paths truncate in the middle, with the full text in the tooltip.
- Column defaults: columns that most users do not need are hidden by default and can be shown from the header's context menu; the status column is one of them.
- File trees: the details Files tab and the add-torrent dialog share one folder tree: folders first, chevron disclosure, 16 pt indent per level, the folder icon in the accent color. A folder row shows the total size, progress weighted by size, and a mixed checkbox and priority when its files differ.
- Files tab: the tree starts collapsed, showing the first level only, skips a single top-level folder, and keeps what is expanded until another torrent is selected. While a filter is active every folder is expanded.

## Dock tile and menu bar

- Dock badges: download in the accent color, upload in the upload color, at 0.9 opacity, with white bold text. Both appearances use the light values, because white text is too faint on the dark ones (`DockTileView.swift`).
- Menu bar item: plain text `↓ speed  ↑ speed` in monospaced digits, without colors.

## Accessibility

- Increase Contrast and dark mode: handled by system colors; each custom color set has a dark value.
- Color alone: the progress column relies on color by design. The tooltip and the optional status column give the same information as text.
- Known limits: orange and red are close for people with red-weak vision; checking and moving share one color; an unreachable tracker has no mark in the progress column.

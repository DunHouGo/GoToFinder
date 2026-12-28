# GoToFinder User Guide

GoToFinder is a macOS menu bar utility that places frequently used folders beside Open and Save dialogs. It helps you jump to favorites, recent folders, per-app memory, or the current Finder folder. Global quick search also provides live `/` and `~` path completion, finds imported Finder sidebar favorites, and searches for and launches installed apps.

## General

| Order | Setting | Description |
| --- | --- | --- |
| 1 | Language | Follow System, Chinese, or English. Changes apply immediately across menus, overlays, and onboarding. |
| 2 | Launch at Login | Register GoToFinder as a macOS login item. The app must be installed in `/Applications`; the current registration status appears beside it. |
| 3 | Show in Dock | Show or hide the Dock icon. When the menu bar item is hidden, return to GoToFinder from the Dock or with `⌘Tab`. |
| 4 | Version | The installed app version. |

## Behavior

Use the segmented control at the top to switch between the Jump and Search settings.

### Jump

| Order | Setting | Description |
| --- | --- | --- |
| 1 | Auto-jump | When a file dialog opens, try to jump to a recent folder automatically. |
| 2 | Target Priority | Choose Finder folder first, app memory first, Finder folder only, or app memory only. |
| 3 | Finder Folder Age | Treat the Finder folder as stale after the selected number of minutes. Range: 1–1440 minutes. |
| 4 | Click Mode | Jump on single click, select on single click and jump on double click, or hide the jump bar. |
| 5 | Overlay Position | Automatic, below dialog, above dialog, or sidebar. |
| 6 | Overlay Background Opacity | Adjusts only the overlay backdrop while keeping text and icons opaque; the lower bound is clamped for contrast. |
| 7 | Show Address Bar on Jump | Show the macOS Go to Folder form. When off, common sidebar locations are selected directly; other folders still use the system form and submit as soon as it is ready. |
| 8 | Type to Filter Panel | When enabled, typed text filters both the jump suggestions and the file list in the dialog. |

### Search

| Order | Setting | Description |
| --- | --- | --- |
| 1 | Quick Search Hotkey | Click the button and record any combination containing `⌘/⌥/⌃`; press Esc to cancel. If the combination is taken, the previous key is kept. |
| 2 | Hotkey Status | Shows whether the global shortcut registered and whether the fallback event monitor is active. |
| 3 | Activation | Choose Hotkey only, Double-Control only (press Control twice within 0.35 seconds; requires Accessibility), or both. |
| 4 | Finder Scan Depth | Automatic (read-only indicator showing 1–3 levels chosen from the current folder size). Legacy manual depth only acts as an upper cap. |
| 5 | Excluded Folders & Extensions | Manage excluded folder names, absolute path prefixes, and file extensions. Excluding a folder excludes its subtree; extension rules apply to files only. |

Quick search opens in Apps mode. Press `⌘1` / `⌘2`, or use the segmented control, to switch between Apps and Folders. Folders mode searches favorites, recent folders, per-app memory, the current Finder folder, and its shallow subfolders. Apps mode searches by name in `/Applications`, `/System/Applications`, system utilities, and `~/Applications`. Entering a path beginning with `/` or `~` switches back to Folders mode and completes immediate child directories live in the background. Press Return on a folder to navigate the current file dialog, or open it in Finder when no dialog is present. Press Return on an app to launch it. With an empty query all apps are listed: pinned first (`⌘P` or right click), then recently launched, then by name. Extra app launch directories can be added in Settings.

While the bar input is active, `⌘V` pastes a single-line path, `⌘A` selects all, and `←`/`→` moves the caret. Sidebar mode also displays a visible blinking caret hint while accepting input. If a valid folder path is in your clipboard when activating GoToFinder, a prompt offers to jump to it directly.

## Memory

| Order | Setting | Description |
| --- | --- | --- |
| 1 | Favorites | See the favorite count and manage saved folders. Favorites are global and appear first. |
| 2 | Recent Folders | See recent folders and visit counts; dwelling in a Finder folder for 3 seconds also records it as recent. Clear removes only recent history. |
| 3 | Per-app Memory | Manage the last jump folder for each app; disable auto-jump or pin an app's memory independently. |
| 4 | Finder | See the folder most recently activated in Finder and clear that record. |
| 5 | Retention | Keep recent history for 7, 30, or 90 days, or forever. |
| 6 | Prune Now | Immediately remove history older than the retention period. Disabled when Forever is selected. |
| 7 | Export JSON | Export local memory to a JSON file. |

The Favorites manager supports drag reordering for `⌃1–9`, unpinning, and clearing all favorites. Choose Import from Finder and select the Finder sidebar favorites file (`.sfl4` / sharedfilelist). Imported folders become GoToFinder global favorites and are available in Folders mode. Import is manual; Finder's sidebar is not synchronized automatically. Reading the Finder favorites file may require Full Disk Access for GoToFinder.

## Permissions

| Order | Setting | Description |
| --- | --- | --- |
| 1 | Accessibility | Read file dialogs and their controls, and perform folder jumps. |
| 2 | Input Monitoring | Synthesize `⌘⇧G` and keystrokes to navigate system file dialogs. |

Each permission shows its current status and provides controls to request access or open System Settings. Restart GoToFinder after changing permissions when prompted.

## Diagnostics

| Order | Setting | Description |
| --- | --- | --- |
| 1 | Write Diagnostic Log | Control whether new entries are written to daily rolling log files (`gotofinder-YYYY-MM-DD.log`, keeping the newest 7 days by default). Existing logs are kept when logging is off. |
| 2 | Open a Test Dialog | Open a GoToFinder-owned file dialog to check jump interaction. |
| 3 | Diagnose Frontmost Dialog | Wait three seconds, inspect the frontmost file dialog, and create a diagnostic report. |
| 4 | Open Log Folder | Open the folder containing GoToFinder logs in Finder. |
| 5 | Clear Local History | Remove recent folders, per-app memory, and the Finder folder record. Favorites are kept. |

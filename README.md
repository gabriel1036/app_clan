# App Clan

Group the Mac apps you are using into what looks like a single window. The group's list sits along the left edge of the
current app, or above it like browser tabs. Click an icon to show that app; the rest of the group is hidden.

This is an experimental build. App Clan is not affiliated with any app you add to a group.

## Install

1. Download the `.dmg` from [Releases](https://github.com/gabriel1036/app_clan/releases/latest) and drag App Clan into Applications.
2. The app is not notarized, so macOS blocks the first launch. Dismiss the message, open System Settings → Privacy & Security,
   scroll to Security and click **Open Anyway**.
3. Grant permission to arrange windows, also in Privacy & Security:
   - **macOS 27.3 or later:** under **System & App Protection Override** (not Accessibility), click **Choose Apps** and select
     only the apps in your group. Add Dock if you want unread counts.
   - **Earlier versions:** turn on App Clan under **Accessibility**. This covers all apps.

Requires macOS 14 or later, on Apple silicon or Intel (not yet tested on a real Intel Mac).

App Clan uses Vietnamese if your Mac does, and English otherwise. To choose for App Clan alone, go to
System Settings → General → Language & Region → Applications.

## Usage

| To | Do this |
| --- | --- |
| Add an app | Click **+**, drag the app in from Finder, or drag an open window onto the list by its title bar |
| Switch apps | Click an icon or press ⌃⌥1…⌃⌥9; ⌃⌥Tab for the next app, ⌃⌥⇧Tab for the previous one |
| Find an app or window in any group | ⌃⌥F |
| Open every app in the group | **⋯** → **Open All Apps** |
| Drop a file into another app | Hold the file over its icon for half a second, then drop it in the window |
| Move the group | Drag an empty part of the list, or the app window itself |
| Zoom | Double-click the app's title bar; the list stays visible. Double-click again to go back |
| Reorder | Press and hold an icon or tab, then drag |
| Rename, color, remove or close a window | Right-click the icon or tab |
| Put the list on the left or on top | **⋯** → **List Position** |

On a tab, **×** removes the app from the group but leaves the app and its window open.

### Side by side

Right-click an icon → **Show Side by Side With** and choose another app or window. The two then show and hide together.

- A group can hold several pairs, each with its own split. An app or window with its own icon can be in one pair at a time.
- Drag the divider to resize; double-click it for equal halves.
- Right-click for **Swap Places**, **One Above the Other** or **Show Alone**, which ends the pair.

### Several windows of one app

Each icon stands for one window. To add another, open it in the app, then right-click the app's icon → **Add Another Window**.
With **Add New Windows Automatically**, new windows get an icon when they open and lose it when they close.

A dimmed icon means its window is closed. Reopen the window and the icon finds it again by title.

### Several groups

Each group has its own window. Use the **⋯** menu to create, reopen, rename, close or delete groups. Closing a group
shows its apps again and keeps the list, unless the group is empty. An app and all its windows belong to one group at a time.

A group's name appears at the start of its list. Click it to rename the group, or drag it to move the group. With the list on top,
the name is hidden when the tabs need the room.

### Settings

**⋯** → **Settings…** covers opening at login, opening all apps with their group, the list position for new groups, and shortcuts.
Shortcuts act on the group used last, preferring one on the current desktop.

### Mission Control (experimental)

The group's icons appear next to its thumbnail in Mission Control. Click one to go to that app.

## Privacy

App Clan does not read window contents, capture the screen or connect to the network. It uses the Accessibility API to:

- read and set the position, size and state of windows in the group;
- read window titles, and unread counts from the Dock;
- check where a window from another app is while you drag it, in case you drop it on the list.

Titles are saved to disk only for apps with several icons, to match windows later.

Everything is stored in `~/Library/Application Support/AppClan/`, one file per group (`clan.json`, `clan-2.json`…).
If a group file is damaged, App Clan tells you, keeps it under a name like `clan-damaged.json` and opens an empty group instead.
To restore a repaired file, quit App Clan and give the file its old name back.

Quitting App Clan shows the grouped apps it has hidden; those you hid yourself stay hidden. After a crash, the next launch restores the apps and windows it had hidden.

## Limitations

- macOS cannot embed another app's window, so windows are only placed next to the list. In Mission Control, a pair appears as
  two windows.
- Windows without an icon are left alone. If an app has one, App Clan does not hide the app; it moves the grouped windows to a
  screen corner, where one pixel stays visible.
- After an app restarts, windows are matched by title, so a changed title can cause a wrong match.
- Full-screen apps can be switched to but not arranged.
- Apps with a fixed or large minimum size may not fit the group's frame. Terminal resizes by whole lines, so it is often
  slightly shorter.
- With one display, choosing an app on another desktop switches to that desktop. With two or more displays and "Displays have
  separate Spaces" on, the app comes to the current one.
- Windows on other desktops may be missing from the list of windows to add.

## Development

Requires macOS 14 or later and Xcode.

```bash
./scripts/build.sh                # build, and restart App Clan if it is running
open "build/App Clan.app"
swift test
./scripts/package.sh              # package the download into build/release/
swift scripts/make-icon.swift     # redraw Resources/AppIcon.icns
"build/App Clan.app/Contents/MacOS/AppClan" --snapshot /tmp/bar   # render the UI to PNG
log show --last 5m --predicate 'subsystem == "dev.appclan.mac"'   # app switching times
```

Builds are signed ad hoc, so you may need to grant permission again after each one.

Text in the code is English. Add the Vietnamese translation of any new text to `Resources/vi.lproj/Localizable.strings`.

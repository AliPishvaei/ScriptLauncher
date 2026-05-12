# Script Launcher

A tiny macOS menu bar app (in the spirit of [Clipy](https://clipy-app.com/)) that lets you define
named bash scripts and run them with one click from the system status bar.

- Lives in the menu bar (no Dock icon).
- Click the icon → drop‑down menu of your saved scripts → click a name → it runs in the background.
- A built-in **Manage Scripts…** window lets you add, edit, reorder and delete scripts.
- Scripts persist to `~/Library/Application Support/com.local.ScriptLauncher/scripts.json`.
- Optional **Launch at Login** toggle (uses `SMAppService`, macOS 13+).
- Failed scripts post a notification with the exit code; the manage window shows the captured
  stdout / stderr from the last run.

## Requirements

- macOS 13 Ventura or later
- Xcode 15 or later

## Build & run

1. Open `ScriptLauncher.xcodeproj` in Xcode.
2. Select the **ScriptLauncher** scheme and the **My Mac** destination.
3. Press ⌘R.

The first time you run, macOS will ask for permission to send notifications. If a script touches
protected folders (Desktop, Downloads, Documents, etc.) you'll get the usual TCC prompt the
first time.

> The app is built as an **agent** (`LSUIElement = true`), so it has no Dock icon and no main
> window — just the menu bar item. To quit it, click the icon and choose **Quit**.

## Adding a script

1. Click the menu bar icon → **Manage Scripts…**
2. Click **+**, give it a display name (e.g. *"Flush DNS"*), and paste the bash command
   (e.g. `sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder`).
3. Hit **Save**. The new entry appears in the menu immediately.

Scripts are run with `/bin/bash -lc "<your command>"`, so your usual login shell PATH and
profile are loaded. Multi-line commands and pipelines work as you'd expect.

## Notes & limitations

- Commands that need `sudo` will only work non-interactively (e.g. via a passwordless sudoers
  rule). There is no GUI password prompt in v1.
- This is for personal/local use — the project is **not** code-signed or notarized. Sign with
  your own Developer ID in *Signing & Capabilities* if you want to move the built `.app` to
  another Mac.
- The App Sandbox is **disabled** on purpose — sandboxing would block running arbitrary user
  scripts. If you want sandboxing, you'll need to wrap each command in a helper tool with the
  appropriate entitlements.

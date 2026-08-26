# ZigAway

[![Build and Release](https://github.com/overjt/ZigAway/actions/workflows/main.yml/badge.svg)](https://github.com/overjt/ZigAway/releases)

ZigAway is a cross-platform system tray application that prevents screen savers and auto-lock by simulating subtle mouse movements. Written in Zig.

## Features

- 🖱️ Prevents screen lock by simulating imperceptible mouse movements
- 🎯 System tray integration for easy access
- ⌨️ Global keyboard shortcut toggle (Cmd+Shift+J on macOS, Alt+Shift+J elsewhere)
- ⚙️ Settings window (interval, amplitude, updates, autostart) with live apply
- 🔔 Update checks against GitHub Releases, fully disableable
- 🔄 Cross-platform support (Linux, macOS, Windows)

## Installation

### macOS

Download the **ZigAway-Installer.dmg** from the [latest release](https://github.com/overjt/ZigAway/releases/latest):

1. Open the DMG file
2. Drag the ZigAway icon to the Applications folder
3. Launch ZigAway from your Applications folder
4. The app will appear in your system tray

> **First launch warning?** ZigAway is not signed with an Apple Developer ID
> certificate, so recent macOS versions may show a misleading
> *"ZigAway is damaged and can't be opened"* alert (Gatekeeper quarantine).
> The app is fine — remove the quarantine flag with:
>
> ```bash
> xattr -dr com.apple.quarantine /Applications/ZigAway.app
> ```
>
> If you prefer no warning at all, build from source (see below): a binary
> compiled on your own machine is not quarantined.

**Accessibility permission (required)**: moving the cursor needs macOS
Accessibility control. On first launch ZigAway asks the system to prompt you;
grant it under **System Settings → Privacy & Security → Accessibility**.
Without it, everything works except the cursor won't move (macOS drops the
events silently). Since builds are ad-hoc signed, re-grant after each update
if the toggle stops working.

### Linux

Download the **zigaway-linux-amd64** binary from the [latest release](https://github.com/overjt/ZigAway/releases/latest):

```bash
chmod +x zigaway-linux-amd64
./zigaway-linux-amd64
```

Requires X11 and GTK3/libayatana-appindicator at runtime (`libx11-6`, `libxtst6`, `libgtk-3-0`, `gir1.2-ayatanaappindicator3-0.1` or equivalents).

### Windows

Download the **zigaway-windows-amd64.exe** from the [latest release](https://github.com/overjt/ZigAway/releases/latest) and run it.

## Usage

Once running, ZigAway appears in your system tray:

- Click the tray icon to open the menu, then "Toggle" to enable/disable jiggling
- Use the keyboard shortcut (Cmd+Shift+J on macOS, Alt+Shift+J elsewhere) to toggle
- "Settings..." opens the settings window (see below)
- "Check for Updates..." queries GitHub Releases immediately; if a newer
  version exists, a "New version vX.Y.Z" row appears at the top of the menu
  and opens the download page when clicked
- Click "Quit" in the menu to exit the application

## Settings

The settings window (tray menu → "Settings...") tweaks everything at runtime —
changes apply immediately and persist to a JSON file:

| Setting | Meaning |
| --- | --- |
| Tick interval | How often the jiggler moves the cursor (50–1000 ms) |
| Jitter amplitude | Maximum pixel offset per move (1–50 px) |
| Check for updates automatically | Enables/disables all automatic update checks |
| Check every | Hours between automatic checks (6/12/24/48) |
| Check Now | Immediate manual check (works even when automatic checks are off) |
| Start at login | OS login item (SMAppService / registry Run key / `~/.config/autostart`) |
| Start enabled | Whether jiggling is active right after launch |

Settings file locations:

- macOS: `~/Library/Application Support/ZigAway/settings.json`
- Linux: `$XDG_CONFIG_HOME/zigaway/settings.json` (or `~/.config/zigaway/`)
- Windows: `%APPDATA%\ZigAway\settings.json`

The `--interval` and `--amplitude` CLI flags still work and override the file
for that single run. A missing or corrupt settings file falls back to
defaults, so a bad hand-edit can never break startup.

### Update checks

ZigAway checks `https://api.github.com/repos/overjt/ZigAway/releases/latest`
once at startup (after a short delay) and then periodically, comparing the
latest release tag against the running version. Nothing is ever downloaded
or installed automatically — a newer release only surfaces a menu row that
opens the releases page in your browser.

To disable all automatic checks, untick "Check for updates automatically" in
the settings window (or set `"check_updates": false` in the settings file).
"Check for Updates..." in the tray menu always works as a manual override.

## Versioning

ZigAway follows [Semantic Versioning](https://semver.org/) with `v`-prefixed
Git tags (`v1.2.3`). Every push to `master` and every PR runs CI (tests +
builds), but a GitHub release is only published when a version tag is pushed:

```bash
git tag v1.2.3
git push origin v1.2.3
```

How to pick the next number:

- **Patch** (`v1.2.4`): bug fixes, no behavior changes
- **Minor** (`v1.3.0`): new features, backwards compatible
- **Major** (`v2.0.0`): breaking changes

The release notes are generated automatically from the commits and PRs since
the previous tag. Release artifacts carry the version in their names
(`zigaway-1.2.3-linux-amd64`, `ZigAway-1.2.3-Installer.dmg`, ...), and the
binary reports it via `zigaway --version`.

## Building from Source

Requirements: [Zig 0.16.0](https://ziglang.org/download/).

```bash
# Core unit tests (headless, runs on any host)
zig build test

# Native build
zig build -Doptimize=ReleaseSmall

# Cross-compilation examples
zig build -Doptimize=ReleaseSmall -Dtarget=x86_64-windows-gnu
zig build -Doptimize=ReleaseSmall -Dtarget=x86_64-linux-gnu   # needs X11/GTK dev libs when linking
```

Linux builds additionally need `libx11-dev libxtst-dev libgtk-3-dev libayatana-appindicator3-dev`.

## Development

See the [Development Guide](.github/copilot-instructions.md) for architecture details.

## License

MIT

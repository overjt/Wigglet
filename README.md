# ZigAway

[![Build and Release](https://github.com/overjt/ZigAway/actions/workflows/main.yml/badge.svg)](https://github.com/overjt/ZigAway/releases)

ZigAway is a cross-platform system tray application that prevents screen savers and auto-lock by simulating subtle mouse movements. Written in Zig.

## Features

- 🖱️ Prevents screen lock by simulating imperceptible mouse movements
- 🎯 System tray integration for easy access
- ⌨️ Global keyboard shortcut toggle (Cmd+Shift+J on macOS, Alt+Shift+J elsewhere)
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
- Click "Quit" in the menu to exit the application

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

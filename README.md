# Wigglet

[![Build and Release](https://github.com/overjt/Wigglet/actions/workflows/main.yml/badge.svg)](https://github.com/overjt/Wigglet/releases)

Wigglet is a lightweight mouse jiggler for macOS, Windows and Linux. It keeps your computer awake, preventing sleep, screen lock and screensavers, by making small mouse movements from the menu bar or system tray. Written in [Blood](https://github.com/anomalyco/blood).

## Features

- 🖱️ Prevents screen lock by simulating imperceptible mouse movements
- 🎯 System tray integration for easy access
- ⌨️ Global keyboard shortcut (Cmd+Shift+J on macOS, Alt+Shift+J elsewhere; you can change it)
- ⚙️ Settings window (interval, amplitude, updates, autostart) with live apply
- 🔔 One-click updates from GitHub Releases; the checks can be turned off
- 🔄 Cross-platform support (Linux on X11 and Wayland, macOS, Windows)

## Installation

### macOS

Requires macOS 14.4 or newer on Apple Silicon.

Download the **Wigglet-Installer.dmg** from the [latest release](https://github.com/overjt/Wigglet/releases/latest):

1. Open the DMG file
2. Drag the Wigglet icon to the Applications folder
3. Launch Wigglet from your Applications folder
4. The app will appear in your system tray

> **First launch warning?** Wigglet is not signed with an Apple Developer ID
> certificate, so recent macOS versions may show a misleading
> *"Wigglet is damaged and can't be opened"* alert (Gatekeeper quarantine).
> The app is fine — remove the quarantine flag with:
>
> ```bash
> xattr -dr com.apple.quarantine /Applications/Wigglet.app
> ```
>
> If you prefer no warning at all, build from source (see below): a binary
> compiled on your own machine is not quarantined.

**Permission to move the cursor (required)**: without it everything works
except the cursor, because macOS drops the movements silently. Wigglet asks for
it at startup; grant it under **System Settings → Privacy & Security**:

- macOS 27.3 and later: **System & App Protection Override**. Add Wigglet and
  let it control your entire Mac.
- Earlier versions: **Accessibility**. Turn Wigglet on.

While the permission is missing, the menu shows "Allow Wigglet to move the
pointer...".

Up to version 2.2.0 releases are ad-hoc signed, so macOS forgets the permission
with each update: remove Wigglet from the list and add it back. The same goes
for your own builds, unless you sign them with a certificate of yours (see
[Signing macOS builds](#signing-macos-builds)).

### Linux

Download the file for your distribution from the [latest release](https://github.com/overjt/Wigglet/releases/latest).
Each one comes for x86-64 and for ARM64; run `uname -m` if you are not sure which you have.

| Distribution | x86-64 | ARM64 | Install with |
| --- | --- | --- | --- |
| Debian 12+, Ubuntu 24.04+, Linux Mint 22+ | `*_amd64.deb` | `*_arm64.deb` | `sudo apt install ./wigglet_*.deb` |
| Fedora | `*.x86_64.rpm` | `*.aarch64.rpm` | `sudo dnf install ./wigglet-*.rpm` |
| openSUSE Tumbleweed | `*.x86_64.rpm` | `*.aarch64.rpm` | `sudo zypper install --allow-unsigned-rpm ./wigglet-*.rpm` |
| Arch, Manjaro, EndeavourOS | `*-x86_64.pkg.tar.zst` | `*-aarch64.pkg.tar.zst` | `sudo pacman -U ./wigglet-*.pkg.tar.zst` |
| Others with glibc 2.36+ | `*-x86_64.AppImage` | `*-aarch64.AppImage` | `chmod +x Wigglet-*.AppImage`, then run it |

The packages install the dependencies and add Wigglet to the applications menu.
The AppImage needs no installation and brings its own libraries. "Start at
login" remembers where the file is, so tick it again after moving or replacing
the AppImage.

There is also a bare executable, `wigglet-*-linux-amd64` or `-arm64`. It requires X11 and XCB, GTK3 and libayatana-appindicator at runtime (`libx11-6`, `libxcb1`, `libxtst6`, `libgtk-3-0`, `libayatana-appindicator3-1` or equivalents).

GNOME shows tray icons only with the
[AppIndicator extension](https://extensions.gnome.org/extension/615/appindicator-support/),
which Ubuntu includes.

#### Wayland

Ubuntu and most other distributions use Wayland by default.

- **GNOME** (Ubuntu, Fedora Workstation): there is nothing to set up. While Wigglet is on, GNOME
  shows its orange sharing indicator, although Wigglet cannot see the screen; stopping it there
  turns Wigglet off. The shortcut appears among the custom shortcuts in GNOME's settings while
  Wigglet runs.
- **KDE Plasma and others** ask once for the pointer and once for the shortcut. If your desktop has
  no such window for shortcuts, or assigns no key (Hyprland), bind one to `wigglet --toggle` in its
  settings.

If something does not work, `wigglet --doctor` prints what your desktop offers; include it in a
bug report.

### Windows

Download the **wigglet-windows-amd64.exe** from the [latest release](https://github.com/overjt/Wigglet/releases/latest) and run it.

## Usage

Once running, Wigglet appears in your system tray:

- Click the tray icon to open the menu, then "Keep Awake" to turn jiggling on or off
- Or use the keyboard shortcut (Cmd+Shift+J on macOS, Alt+Shift+J elsewhere). If another program
  has it, the menu says so and you can choose a different one in the settings
- `wigglet --toggle` does the same from a script or a shortcut of your desktop
- Starting Wigglet while it is running opens the settings of the running copy
- "Settings..." opens the settings window (see below)
- "Check for Updates..." queries GitHub Releases immediately; if a newer
  version exists, the row changes to "Install vX.Y.Z and Restart", which
  downloads and installs it and starts the new version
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
| Check Now | Immediate manual check (works even when automatic checks are off); becomes "Install Now" when there is a new version |
| Start at login | OS login item (SMAppService / registry Run key / `~/.config/autostart`) |
| Start enabled | Whether jiggling is active right after launch |
| Shortcut | The keys that turn jiggling on and off |

Settings file locations:

- macOS: `~/Library/Application Support/Wigglet/settings.json`
- Linux: `$XDG_CONFIG_HOME/wigglet/settings.json` (or `~/.config/wigglet/`)
- Windows: `%APPDATA%\Wigglet\settings.json`

The `--interval` and `--amplitude` CLI flags still work and override the file
for that single run. A missing or corrupt settings file falls back to
defaults, so a bad hand-edit can never break startup; the corrupt file is kept
as `settings.corrupt.json`.

### Updates

Wigglet checks `https://api.github.com/repos/overjt/Wigglet/releases/latest`
once at startup (after a short delay) and then periodically, comparing the
latest release tag against the running version. A newer release only changes
the menu row; nothing is downloaded until you click "Install vX.Y.Z and
Restart" there, or "Install Now" in the settings. Wigglet then downloads the
file for your kind of installation, compares its SHA-256 digest with the one
GitHub publishes, replaces itself and starts again, with Keep Awake as it was:

| Installed from | What the update does |
| --- | --- |
| DMG (macOS) | Replaces `Wigglet.app` where it is |
| `.exe` (Windows), AppImage, bare executables | Replaces the file and keeps its name |
| `.deb`, `.rpm`, Arch package | Installs the new package with `apt-get`, `dnf`, `zypper` or `pacman`; the desktop asks for the administrator password through `pkexec` |

If that does not work, for example because you may not write to the folder,
the old version stays and the row opens the download page instead.

To disable all automatic checks, untick "Check for updates automatically" in
the settings window (or set `"check_updates": false` in the settings file).
"Check for Updates..." in the tray menu always works as a manual override.

## Versioning

Wigglet follows [Semantic Versioning](https://semver.org/) with `v`-prefixed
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
(`wigglet-1.2.3-linux-amd64`, `Wigglet-1.2.3-Installer.dmg`, ...), and the
binary reports it via `wigglet --version`.

## Building from Source

Requirements: [Blood 0.0.28](https://github.com/anomalyco/blood) (its installer sets it up, and
`package.blood` pins the version) and Clang; on macOS, the Xcode Command Line Tools.

```bash
# Core unit tests (headless, run on any host)
blood test

# Release builds: optimized for speed in dist/speed, for size in dist/small
./build.sh

# Only the small application, with a version number
WIGGLET_VERSION=1.2.3 ./build.sh small wigglet

# macOS bundle and installer, from dist/small/wigglet
WIGGLET_VERSION=1.2.3 ./build-macos-app.sh
WIGGLET_VERSION=1.2.3 ./build-macos-dmg.sh

# Linux packages and AppImage, from dist/small/wigglet; the AppImage needs Docker
WIGGLET_VERSION=1.2.3 ./build-linux-packages.sh
WIGGLET_VERSION=1.2.3 ./build-linux-appimage.sh
```

Linux builds additionally need `libx11-dev libxcb1-dev libxtst-dev libgtk-3-dev libayatana-appindicator3-dev`. Windows builds need LLVM and the Visual Studio Build Tools with a Windows SDK;
run `build.sh` from Git Bash. `BLOOD_TARGET=linux-x64 ./build.sh` cross-compiles, given a sysroot of
the target.

### Signing macOS builds

Without an Apple Developer account, `tools/create-signing-certificate.sh` creates a self-signed
certificate. An application signed with it keeps its permissions from one version to the next,
because macOS recognizes it by the certificate; Gatekeeper's warning at the first launch remains.
The script prints how to use the certificate for local builds and how to store it as the repository
secrets `MACOS_CERTIFICATE` and `MACOS_CERTIFICATE_PASSWORD`, which the release workflow uses.
Without them the signature is ad hoc.

### Verifying a download

Each release includes `SHA256SUMS`. In the folder with the download, run
`sha256sum --check --ignore-missing SHA256SUMS`.

## Development

See the [Development Guide](.github/copilot-instructions.md) for architecture details.

## License

[MIT](LICENSE)

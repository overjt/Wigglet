# GoAway Development Guide

## Project Overview

GoAway is a cross-platform system tray application that prevents screen savers and auto-lock by simulating subtle mouse movements. It runs as a persistent background process with a toggle interface.

## Architecture

**Single-file application** (`main.go`): The entire logic is contained in one file with a straightforward control flow:
- `main()` → initializes systray
- `onReady()` → sets up UI, starts keyboard hook listener, and runs infinite mouse-jiggling loop
- `add()` → registers global keyboard shortcut (Cmd+Shift+J on macOS, Alt+Shift+J elsewhere)

**State management**: Single global `enabled` boolean controls whether mouse jiggling is active.

**Mouse movement**: When enabled, moves cursor ±5 pixels randomly every 100ms using `robotgo.Move()`.

## Platform-Specific Patterns

**Icon handling**: Binary icon data is embedded via build tags:
- `icon/icononunix.go` and `icon/iconoffunix.go` use `//go:build linux || darwin`
- `icon/icononwin.go` and `icon/iconoffwin.go` use `//go:build windows`
- Generated from PNG files using `icon/make_icon.sh` and the `2goarray` tool

**Build constraints**: All builds require `CGO_ENABLED=1` due to native dependencies:
- Linux: Requires X11 libraries (`libx11-dev`, `libxtst-dev`, `libgtk-3-dev`)
- Windows: Requires MinGW cross-compiler (`x86_64-w64-mingw32-gcc`)
- macOS: Builds natively with Xcode tools

## Build & Development

**Local testing** (Linux):
```bash
# Install system dependencies first
sudo apt-get install gcc libx11-dev xorg-dev libxtst-dev libgtk-3-dev libayatana-appindicator3-dev

# Build
CGO_ENABLED=1 go build
```

**Cross-compilation**: Use `build.sh` script, but note it requires platform-specific compilers:
- Windows builds need MinGW: `CC=x86_64-w64-mingw32-gcc CXX=x86_64-w64-mingw32-g++`
- Windows GUI mode: `-ldflags "-H=windowsgui"` flag hides console window

**CI/CD**: `.github/workflows/main.yml` uses separate runners:
- Ubuntu runner for Linux and Windows (cross-compile)
- macOS runner for Darwin builds
- Uploads artifacts and creates releases automatically on push to master

## Key Dependencies

- `github.com/getlantern/systray`: System tray icon and menu (cross-platform)
- `github.com/go-vgo/robotgo`: Mouse/keyboard automation (requires CGO)
- `github.com/robotn/gohook`: Global keyboard hook for shortcuts (requires CGO)

**Critical**: All runtime dependencies require CGO and platform-specific native libraries. Pure Go alternatives don't exist for this functionality.

## Common Tasks

**Regenerate icon files** after updating PNG:
```bash
cd icon
./make_icon.sh iconon.png
./make_icon.sh iconoff.png
```

**Test without building**: Not feasible - this requires a display server and cannot run headless. Test on actual desktop environments.

**Debugging mouse movement**: The 100ms sleep interval (`robotgo.MilliSleep(100)`) and ±5 pixel range are tuned to be imperceptible to users while preventing screen lock.

## Gotchas

- **No tests exist**: This is GUI/automation code that's difficult to unit test
- **Version constraints**: go.mod specifies Go 1.17 minimum, but CI uses Go 1.21.6 - updating requires testing on all platforms
- **Display server required**: Cannot run in CI without X11/Wayland/Windows display
- **Global keyboard hooks**: May require elevated permissions on some systems
- **macOS signing**: Unsigned builds may trigger Gatekeeper warnings

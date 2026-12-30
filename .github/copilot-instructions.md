# Wigglet Development Guide

## Project Overview

Wigglet is a cross-platform system tray application that prevents screen savers and auto-lock by simulating subtle mouse movements. Written entirely in [Blood](https://github.com/anomalyco/blood) 0.0.24, with no C code and no package dependencies.

## Architecture

```
package.blood                 # Toolchain pin, foreign symbols and link libraries per OS
src/
├── main.blood                # `wigglet`: command line, settings, choice of back end
├── app.blood                 # Running application: shared state, ticker + update loops, actions
├── version.blood             # BUILD_VERSION; build.sh replaces it in a staged copy
├── core/
│   ├── config.blood          # Intervals, deltas, UI strings, command-line parsing
│   ├── integers.blood        # Command-line integer syntax
│   ├── settings.blood        # Persistent settings: JSON round-trip, per-OS config dir
│   ├── updater.blood         # GitHub Releases check: version compare, JSON parse, HttpClient
│   ├── jitter.blood          # Seeded random ±N px offset generator (xoshiro256++)
│   ├── app_state.blood       # Thread-safe enabled flag (atomic)
│   └── jiggler.blood         # Decision logic: tick + toggle with tray sync, live amplitude
├── platform/
│   ├── services.blood        # MouseMover / TrayController / UpdateDisplay / MainThread services
│   ├── icons.blood           # Generated from the PNGs by tools/embed-icons.sh
│   ├── macos/                # AppKit tray and settings, Carbon hotkey, CGEvent mouse, NSURLSession
│   ├── linux/                # X11 mouse and hotkey, AppIndicator tray, GTK3 settings, libcurl
│   └── windows/              # Win32 tray, hotkey, mouse, settings and registry, WinHTTP
├── bench/main.blood          # `wigglet-bench`: times parts of the real application
└── tests/                    # Recording layers used by unit tests
```

`packaging/linux/` holds the desktop entry, the icon and the nfpm configuration of the Linux packages, and the AppImage's launcher environment.

Unit tests sit beside the code they test, in `*_tests.blood`.

Icon notes: `src/platform/iconon.png` and `iconoff.png` are the macOS menu bar template images (black glyph, 36x36, the disabled one at 45% alpha); `iconon-white.png`/`iconoff-white.png` are the white variants for Windows/Linux tray bars; `appicon.png` (blue) is used by `build-macos-app.sh` for the bundle icon. Blood cannot embed files, so run `tools/embed-icons.sh` after changing a tray icon.

**Core/platform split**: All decision logic lives in `core/` and `app.blood` and reaches the operating system only through services, so `blood test` covers it headless with recording layers. Each back end is a set of layers for those services plus a `run` function.

**Jiggler strategy**: anchor + jitter. `MouseMover` exposes `position`/`move_to` (absolute coordinates); while enabled the cursor vibrates around an anchor instead of a random walk, and if the user moves the pointer between ticks the jiggler skips a tick and re-anchors (never fights the user). Runtime options: persisted `settings.json`, overridable per run via `--interval <ms>`, `--amplitude <px>`; the settings window applies changes live through atomics.

**Update checks**: `core/updater.blood` asks the GitHub "latest release" API through the `HttpClient` service. Each back end implements it with the operating system's HTTPS stack, which verifies certificates; do not switch to Blood's own TLS. The checks run in `App.run_updates` (startup delay, then every `check_interval_hours`; "Check for Updates..." pokes the same loop). A newer tag surfaces as a hidden-by-default tray menu row that opens the releases page; nothing is ever downloaded or installed automatically.

**Platform contract** (each `platform/<os>/ui.blood`):
- `run(app, seed)` creates the tray, registers the hotkey, provides the service layers and calls `App.run` with the OS event loop, which blocks the main thread until Quit
- Quit calls `App.quit`, which waits for the ticker, before the loop ends
- The `MainThread` layer is the only way other threads reach the interface; `PostedUi` builds the tray and update displays on it

**Callbacks**: foreign callbacks are `@c_fn` functions. They find the interface through the id of a `std.hot` box, which the OS hands back to them as their context pointer. Copy what you need out of the box before calling the OS, because such a call can run another callback. Every `@c_fn` and `extern service` needs `@target(os: ...)`, or it is compiled for the other systems too.

**Foreign functions**: all are declared by hand in `extern service`s, and every symbol, selector and class must be listed in `package.blood`.

## Build & Test

```bash
blood check             # types, effects, ownership
blood lint              # must report 0 findings
blood test              # headless unit tests
./build.sh              # dist/speed and dist/small, both programs
```

## CI/CD

`.github/workflows/main.yml`:
- Ubuntu (x86-64 and arm64), Windows and macOS 15 runners each check, test and build natively
- The Ubuntu runners also build the .deb, .rpm and Arch packages (`build-linux-packages.sh`, nfpm) and the AppImage (`build-linux-appimage.sh`, in a Debian 12 container so that its libraries run on glibc 2.36)
- The macOS runner also builds the .app bundle and DMG installer
- Pushing a `v*.*.*` tag publishes a GitHub release

## Platform Notes

- **macOS**: Objective-C messages are typed `@objc` declarations; handler classes are created at run time with `objc_allocateClassPair`. The hotkey uses Carbon `RegisterEventHotKey` (no accessibility permission needed); movement posts CG mouse events, which need the Accessibility grant.
- **Windows**: a hidden window owns the tray icon (`Shell_NotifyIconW`), menu on click, `RegisterHotKey(Alt+Shift+J)`, `SetCursorPos` moves, GUI subsystem (no console).
- **Linux**: X11 `XGrabKey` hotkey, watched by the GTK main loop, and `XTestFakeMotionEvent` movement; tray via `libayatana-appindicator3` (icons written to the runtime directory). Wayland is not supported (no global hooks).

## Gotchas

- **No GUI tests in CI**: platform glue is verified by compilation per target plus manual smoke testing.
- **macOS signing**: unsigned builds may trigger Gatekeeper warnings.
- **Global keyboard hooks**: may require elevated permissions on some systems (X11 compositors vary).

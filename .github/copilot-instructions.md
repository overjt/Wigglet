# ZigAway Development Guide

## Project Overview

ZigAway is a cross-platform system tray application that prevents screen savers and auto-lock by simulating subtle mouse movements. Written entirely in Zig 0.16.

## Architecture

```
src/
├── main.zig              # Entry point: wiring, ticker + update threads, settings host
├── core_tests.zig        # Test aggregator for the pure-core suite
├── core/
│   ├── config.zig        # Intervals, deltas, UI strings
│   ├── settings.zig      # Persistent settings: JSON round-trip, per-OS config dir
│   ├── updater.zig       # GitHub Releases check: semver compare, JSON parse, HTTPS fetch
│   ├── jitter.zig        # Seeded random ±N px offset generator
│   ├── app_state.zig     # Thread-safe enabled flag (atomic)
│   └── jiggler.zig       # Decision logic: tick + toggle-with-tray-sync, live amplitude
├── platform/
│   ├── types.zig         # MouseMover / TrayController / MenuNotice / SettingsHost vtables
│   ├── macos.zig         # ObjC runtime tray, Carbon hotkey, CGEvent mouse
│   ├── macos_settings.zig# NSWindow settings UI via ObjC runtime, SMAppService autostart
│   ├── windows.zig       # Win32 tray, RegisterHotKey, SendInput
│   ├── windows_settings.zig # Dark Win32 settings UI, HKCU Run autostart
│   ├── linux.zig         # X11/XTest mouse+hotkey, libayatana-appindicator tray
│   └── linux_settings.zig# GTK3 settings window, autostart .desktop
└── tests/
    └── mocks.zig         # Recording mocks used by unit tests
src/platform/iconon.png   # Menu bar template image (enabled): black mouse glyph, 36x36
src/platform/iconoff.png  # Menu bar template image (disabled): same glyph at 45% alpha
```

Icon notes: `src/platform/` also holds `iconon-white.png`/`iconoff-white.png` (white variants for Windows/Linux tray bars) and `appicon.png` (blue, used by `build-macos-app.sh` for the .app/.icns bundle icon). macOS loads the black pair as NSImage template images (`setTemplate:YES`, 18pt) so they adapt to light/dark menu bars automatically. Regenerate all five with the Python generator script if the glyph changes.

**Core/platform split**: All decision logic lives in `core/` and is unit-tested headless (`zig build test`) using recording mocks. Platform modules are thin syscall adapters implementing the vtables in `platform/types.zig` plus a `Platform` struct exposing `init`/`run`/`deinit`.

**Jiggler strategy**: anchor + jitter. `MouseMover` exposes `getPos`/`moveTo` (absolute coordinates); while enabled the cursor vibrates around an anchor instead of a random walk, and if the user moves the pointer between ticks the jiggler skips a tick and re-anchors (never fights the user). Runtime options: persisted `settings.json` (see `core/settings.zig`), overridable per-run via CLI `--interval <ms>`, `--amplitude <px>`; the settings window applies changes live through atomics (interval) and `Jiggler.setAmplitude`.

**Update checks**: `core/updater.zig` fetches the GitHub "latest release" API over HTTPS (`std.http.Client` + system root certs) on a background thread started in `main.zig` (startup delay, then every `check_interval_hours`; manual "Check for Updates..." pokes the same thread). A newer tag surfaces as a hidden-by-default tray menu row (`MenuNotice` vtable) that opens the releases page; nothing is ever downloaded or installed automatically. Users can disable automatic checks from the settings window (`check_updates` in settings.json; manual checks always work).

**Platform contract** (each `platform/<os>.zig`):
- `Platform.init(opts)` — creates tray + mouse mover, registers the global hotkey wired to `opts.on_toggle`
- `Platform.run()` — blocks the main thread in the OS event loop until Quit
- Quit menu item invokes `opts.on_quit` before terminating the loop
- Tray implementations marshal icon updates onto their own UI thread where required

**No @cImport anywhere**: all foreign functions are declared manually as externs, so cross-compilation only requires link libraries, not SDK headers (except Linux linking needs the `.so` files installed).

**State management**: single atomic bool in `AppState`; hotkey and menu both call `Jiggler.toggleWithTraySync()`.

**Mouse movement**: when enabled, every 100 ms the pointer moves by an independent uniform offset in [-5, +5] px per axis (imperceptible but resets idle timers).

## Build & Test

```bash
zig build test          # 11 headless unit tests
zig build               # native debug
zig build -Doptimize=ReleaseSmall
zig build -Dtarget=x86_64-windows-gnu   # cross-compile from any host
```

## CI/CD

`.github/workflows/main.yml`:
- Ubuntu runner: tests + Linux x86_64 build + Windows x86_64 cross-build (no MinGW; Zig bundles it)
- macOS 14 runner: tests + native arm64 build, .app bundle and DMG installer
- Automatic GitHub release on push to master

## Platform Notes

- **macOS**: tray built via the Objective-C runtime directly (`objc_msgSend`, runtime class created with `objc_allocateClassPair`); hotkey uses Carbon `RegisterEventHotKey` (no accessibility permission needed); movement posts CG mouse events.
- **Windows**: hidden window owns the tray icon (`Shell_NotifyIconW`), menu on click, `RegisterHotKey(Alt+Shift+J)`, `SendInput` relative moves, GUI subsystem (no console).
- **Linux**: X11 `XGrabKey` hotkey + `XTestFakeMotionEvent` movement; tray via `libayatana-appindicator3` (icons extracted from embedded PNGs to a temp dir). Wayland is not supported (no global hooks).

## Gotchas

- **No GUI tests in CI**: display servers cannot run headless; platform glue is verified by compilation per target plus manual smoke testing.
- **macOS signing**: unsigned builds may trigger Gatekeeper warnings.
- **Global keyboard hooks**: may require elevated permissions on some systems (X11 compositors vary).

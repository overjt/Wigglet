# Wigglet Development Guide

## Project Overview

Wigglet is a cross-platform system tray application that prevents screen savers and auto-lock by simulating subtle mouse movements. Written entirely in [Blood](https://github.com/anomalyco/blood) 0.0.28, with no C code and no package dependencies.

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
│   ├── updater.blood         # GitHub Releases: version compare, JSON parse, choice and download of the file
│   ├── jitter.blood          # Seeded random ±N px offset generator (xoshiro256++)
│   ├── app_state.blood       # Thread-safe enabled flag (atomic)
│   ├── jiggler.blood         # Decision logic: tick, live amplitude
│   ├── menu.blood            # Status, menu rows and tooltip as plain data; UiChange
│   ├── hotkey.blood          # The global shortcut: choices, labels, settings syntax
│   └── commands.blood        # Single instance: a second copy's request to the first one
├── platform/
│   ├── services.blood        # MouseMover, Installer and MainThread services
│   ├── replace.blood         # Shared by the installers: replace a running program, start the new one
│   ├── network.blood         # HTTPS in Blood: pkg/http over pkg/tls
│   ├── icons.blood           # Generated from the PNGs by tools/embed-icons.sh
│   ├── macos/                # AppKit tray and settings, Carbon hotkey, CGEvent mouse
│   ├── linux/                # X11, GNOME or portals for mouse and hotkey, AppIndicator tray, GTK3 settings, --doctor
│   └── windows/              # Win32 tray, hotkey, mouse, settings and registry
├── bench/main.blood          # `wigglet-bench`: times parts of the real application
└── tests/                    # Recording layers used by unit tests
```

`packaging/linux/` holds the desktop entry, the icon and the nfpm configuration of the Linux packages, and the AppImage's launcher environment.

Unit tests sit beside the code they test, in `*_tests.blood`.

Icon notes: `src/platform/iconon.png` and `iconoff.png` are the macOS menu bar template images (black glyph, 36x36, the disabled one at 45% alpha); `iconon-white.png`/`iconoff-white.png` are the white variants for Windows/Linux tray bars; `appicon.png` (blue) is used by `build-macos-app.sh` for the bundle icon. Blood cannot embed files, so run `tools/embed-icons.sh` after changing a tray icon.

**Core/platform split**: All decision logic lives in `core/` and `app.blood` and reaches the operating system only through services, so `blood test` covers it headless with recording layers. Each back end is a set of layers for those services plus a `run` function.

**Jiggler strategy**: anchor + jitter. `MouseMover` exposes `position`/`move_to` (absolute coordinates); while enabled the cursor vibrates around an anchor instead of a random walk, and if the user moves the pointer between ticks the jiggler skips a tick and re-anchors (never fights the user). Runtime options: persisted `settings.json`, overridable per run via `--interval <ms>`, `--amplitude <px>`; the settings window applies changes live through atomics.

**Updates**: `core/updater.blood` asks the GitHub "latest release" API through `http.Client`, which `platform/network.blood` provides with Blood's own `pkg/http` and `pkg/tls` on every system. That TLS is unaudited, by choice of the maintainer: it carries the downloads too, which are compared with the SHA-256 digest from the same API. Tests answer with `http.Client.Stub`. The checks run in `App.run_updates` (startup delay, then every `check_interval_hours`; "Check for Updates..." pokes the same loop). A newer tag turns the update row into "Install ... and Restart"; only that click (or "Install Now" in the settings) downloads anything. `App.install_update` then picks the asset by `Package.file_name`, which must match the names `main.yml` publishes, and hands the bytes to the `Installer` layer of the back end (`platform/<os>/install.blood`). Success posts `UiChange.Restart`: the main thread quits and the new copy starts once the old one is gone, with `--on` if it was jiggling. Any failure turns the row into a link to the releases page.

**Platform contract** (each `platform/<os>/ui.blood`):
- `run(app, seed, socket)` (Windows has no socket) creates the tray, registers the hotkey, provides the service layers and calls `App.run` with the OS event loop, which blocks the main thread until Quit
- Quit calls `App.quit`, which waits for the ticker, before the loop ends
- Other threads reach the interface only by posting a `UiChange` through the `MainThread` layer. The main thread folds it into its `Status` and draws that: `menu_rows` always returns the same rows in the same order, so labels, visibility and check marks are decided in `core/menu.blood` and tested there
- A shortcut that another program has is a `HotkeyState`, not a startup error; so is a missing permission (`PointerState`, which the ticker polls)
- One copy runs at a time. `App.run_commands` listens on a Unix socket; Windows finds the tray window and posts a message

**Callbacks**: foreign callbacks are `@c_fn` functions. They find the interface through the id of a `std.hot` box, which the OS hands back to them as their context pointer. Copy what you need out of the box before calling the OS, because such a call can run another callback. Every `@c_fn` and `extern service` needs `@target(os: ...)`, or it is compiled for the other systems too.

**Settings**: controls apply at once through `App.apply_settings`; the ticker writes the file once they have been left alone for half a second.

**Core purity**: `core/purity_tests.blood` fails when a file in `core/` names a foreign function or a back end.

**Foreign functions**: all are declared by hand in `extern service`s, and every symbol, selector and class must be listed in `package.blood`.

**Packages**: `package.lock` pins `http`, `tls` and what they need to the release tag of the compiler; run `blood pkg update` after changing `toolchain`.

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
- **Windows**: a hidden window owns the tray icon (`Shell_NotifyIconW`), menu on click, `RegisterHotKey`, `SetCursorPos` moves, GUI subsystem (no console).
- **Linux, tray**: `libayatana-appindicator3` (icons written to the runtime directory).
- **Linux, X11**: `xcb_grab_key_checked` on a connection of its own, watched by the GTK main loop, and `XTestFakeMotionEvent` movement. XCB tells the caller that a grab failed; Xlib only tells a process-wide error handler.
- **Linux, Wayland**: `XGrabKey` and XTest succeed there without any effect, so `session_is_wayland` picks other ways, all over D-Bus.
  - GNOME: `mutter.blood` moves the pointer through `org.gnome.Mutter.RemoteDesktop`, which asks nothing, and `gnome_shortcut.blood` keeps a custom shortcut that runs `wigglet --toggle` in GNOME's settings while the program runs. GNOME ends the pointer session when the screen locks; it is opened again after unlocking.
  - Others: `portal.blood` uses the `RemoteDesktop` portal, with a single-use restore token in `pointer-token` so that it asks once, and `GlobalShortcuts`, which needs the application id that `Registry.Register` sets if `wigglet.desktop` is installed. The desktop may choose other keys, or none (Hyprland).
  - Nothing there tells the pointer's position, so user activity is detected through Mutter's idle monitor.

## Gotchas

- **No GUI tests in CI**: platform glue is verified by compilation per target plus manual smoke testing.
- **macOS signing**: ad hoc unless `WIGGLET_SIGN_P12` is set (see the README); either way Gatekeeper warns.
- **Test Linux in a real Wayland session**: everything may look fine under Xvfb and do nothing on a default Ubuntu.

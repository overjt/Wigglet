[![Build and Release](https://github.com/overjt/goaway/actions/workflows/main.yml/badge.svg)](https://github.com/overjt/goaway/actions/workflows/main.yml)

# GoAway

GoAway is a cross-platform system tray application that prevents screen savers and auto-lock by simulating subtle mouse movements.

## Features

- 🖱️ Prevents screen lock by simulating imperceptible mouse movements
- 🎯 System tray integration for easy access
- ⌨️ Global keyboard shortcut toggle (Cmd+Shift+J on macOS, Alt+Shift+J elsewhere)
- 🔄 Cross-platform support (Linux, macOS, Windows)

## Installation

### macOS

Download the **GoAway-Installer.dmg** from the [latest release](https://github.com/overjt/goaway/releases/latest):

1. Open the DMG file
2. Drag the GoAway icon to the Applications folder
3. Launch GoAway from your Applications folder
4. The app will appear in your system tray

### Linux

Download the **goaway-linux-amd64** binary from the [latest release](https://github.com/overjt/goaway/releases/latest):

```bash
chmod +x goaway-linux-amd64
./goaway-linux-amd64
```

### Windows

Download the **goaway-windows-amd64.exe** from the [latest release](https://github.com/overjt/goaway/releases/latest) and run it.

## Usage

Once running, GoAway appears in your system tray:

- Click the tray icon to enable/disable mouse jiggling
- Use the keyboard shortcut (Cmd+Shift+J on macOS, Alt+Shift+J elsewhere) to toggle
- Click "Quit" in the menu to exit the application

## Building from Source

See the [Development Guide](.github/copilot-instructions.md) for detailed build instructions.

## License

MIT

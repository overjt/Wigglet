#!/bin/bash

# Script to create a macOS .app bundle for Wigglet

set -e

APP_NAME="Wigglet"
VERSION="${WIGGLET_VERSION:-dev}"
# The binary to package; build it first with ./build.sh.
BINARY="${WIGGLET_BINARY:-dist/small/wigglet}"
BUILD_DIR="build"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

# Clean previous build
rm -rf "${BUILD_DIR}"
mkdir -p "${MACOS_DIR}"
mkdir -p "${RESOURCES_DIR}"

# Copy the binary
if [ ! -f "${BINARY}" ]; then
    echo "Error: Binary ${BINARY} not found. Please run ./build.sh first."
    exit 1
fi

cp "${BINARY}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

# Create Info.plist
cat > "${CONTENTS_DIR}/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>com.overjt.wigglet</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.4</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
</dict>
</plist>
EOF

# Create the icon file (we'll use the PNG for now, ideally should be .icns)
# For a proper .icns file, we would need to use iconutil on macOS
# For now, we'll try to create a simple .icns or use PNG
if command -v iconutil &> /dev/null && command -v sips &> /dev/null; then
    # Create iconset
    ICONSET_DIR="${BUILD_DIR}/AppIcon.iconset"
    mkdir -p "${ICONSET_DIR}"
    
    # Generate different sizes from the PNG
    sips -z 16 16     src/platform/appicon.png --out "${ICONSET_DIR}/icon_16x16.png" &> /dev/null || true
    sips -z 32 32     src/platform/appicon.png --out "${ICONSET_DIR}/icon_16x16@2x.png" &> /dev/null || true
    sips -z 32 32     src/platform/appicon.png --out "${ICONSET_DIR}/icon_32x32.png" &> /dev/null || true
    sips -z 64 64     src/platform/appicon.png --out "${ICONSET_DIR}/icon_32x32@2x.png" &> /dev/null || true
    sips -z 128 128   src/platform/appicon.png --out "${ICONSET_DIR}/icon_128x128.png" &> /dev/null || true
    sips -z 256 256   src/platform/appicon.png --out "${ICONSET_DIR}/icon_128x128@2x.png" &> /dev/null || true
    sips -z 256 256   src/platform/appicon.png --out "${ICONSET_DIR}/icon_256x256.png" &> /dev/null || true
    sips -z 512 512   src/platform/appicon.png --out "${ICONSET_DIR}/icon_256x256@2x.png" &> /dev/null || true
    sips -z 512 512   src/platform/appicon.png --out "${ICONSET_DIR}/icon_512x512.png" &> /dev/null || true
    cp src/platform/appicon.png "${ICONSET_DIR}/icon_512x512@2x.png" &> /dev/null || true
    
    # Create .icns file
    iconutil -c icns "${ICONSET_DIR}" -o "${RESOURCES_DIR}/AppIcon.icns" || cp src/platform/appicon.png "${RESOURCES_DIR}/AppIcon.icns"
    
    # Clean up iconset
    rm -rf "${ICONSET_DIR}"
else
    # Fallback: just copy the PNG
    cp src/platform/appicon.png "${RESOURCES_DIR}/AppIcon.icns"
fi

# Seal the whole bundle. The linker only signs the bare binary, and macOS ties
# the Accessibility grant and the login item to a valid bundle signature.
codesign --force --sign - "${APP_BUNDLE}"
codesign --verify --strict "${APP_BUNDLE}"

echo "✅ macOS .app bundle created at ${APP_BUNDLE}"

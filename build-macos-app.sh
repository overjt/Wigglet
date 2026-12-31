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
#
# With WIGGLET_SIGN_P12 and WIGGLET_SIGN_PASSWORD (see tools/create-signing-certificate.sh) the
# signature stays the same from release to release, and with it the grant; without them it is ad hoc.
if [ -n "${WIGGLET_SIGN_P12:-}" ]; then
    # A keychain of its own, so that nobody's login keychain changes.
    SIGN_DIR="$(mktemp -d)"
    KEYCHAIN="${SIGN_DIR}/signing.keychain-db"
    KEYCHAIN_PASSWORD="$(/usr/bin/openssl rand -hex 24)"
    # macOS 15's codesign finds the key only in a keychain of the search list, so the list includes
    # this one until the script ends.
    SEARCH_LIST=()
    while IFS= read -r LISTED; do
        SEARCH_LIST+=("${LISTED}")
    done < <(security list-keychains -d user | sed -e 's/^ *"//' -e 's/"$//')
    clean_up_signing() {
        security list-keychains -d user -s ${SEARCH_LIST[@]+"${SEARCH_LIST[@]}"} || true
        security delete-keychain "${KEYCHAIN}" 2> /dev/null || true
        rm -rf "${SIGN_DIR}"
    }
    trap clean_up_signing EXIT
    security create-keychain -p "${KEYCHAIN_PASSWORD}" "${KEYCHAIN}"
    security import "${WIGGLET_SIGN_P12}" -k "${KEYCHAIN}" -P "${WIGGLET_SIGN_PASSWORD:-}" -T /usr/bin/codesign > /dev/null
    security set-key-partition-list -S apple-tool:,apple: -s -k "${KEYCHAIN_PASSWORD}" "${KEYCHAIN}" > /dev/null
    IDENTITY="$(security find-identity -p codesigning "${KEYCHAIN}" | awk '/^ *1\)/ { print $2; exit }')"
    [ -n "${IDENTITY}" ] || { echo "Error: ${WIGGLET_SIGN_P12} holds no code-signing certificate" >&2; exit 1; }
    security list-keychains -d user -s "${KEYCHAIN}" ${SEARCH_LIST[@]+"${SEARCH_LIST[@]}"}
    codesign --force --keychain "${KEYCHAIN}" --sign "${IDENTITY}" "${APP_BUNDLE}"
else
    codesign --force --sign - "${APP_BUNDLE}"
fi
codesign --verify --strict "${APP_BUNDLE}"

echo "✅ macOS .app bundle created at ${APP_BUNDLE}"

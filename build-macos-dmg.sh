#!/bin/bash

# Script to create a macOS DMG installer for ZigAway
# This creates a drag-and-drop installer with a link to /Applications

set -e

APP_NAME="ZigAway"
VERSION="${ZIGAWAY_VERSION:-dev}"
BUILD_DIR="build"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
DMG_NAME="ZigAway-${VERSION}-Installer.dmg"
DMG_TEMP_NAME="ZigAway-${VERSION}-Installer-temp.dmg"
VOLUME_NAME="${APP_NAME}"
DMG_DIR="${BUILD_DIR}/dmg"

# Check if .app bundle exists
if [ ! -d "${APP_BUNDLE}" ]; then
    echo "Error: App bundle ${APP_BUNDLE} not found. Please run build-macos-app.sh first."
    exit 1
fi

# Clean previous DMG build
rm -rf "${DMG_DIR}"
rm -f "${BUILD_DIR}/${DMG_NAME}"
rm -f "${BUILD_DIR}/${DMG_TEMP_NAME}"

# Create DMG staging directory
mkdir -p "${DMG_DIR}"

# Copy the .app bundle to the DMG staging directory
cp -R "${APP_BUNDLE}" "${DMG_DIR}/"

# Create a symbolic link to /Applications
ln -s /Applications "${DMG_DIR}/Applications"

# Create a temporary DMG
echo "Creating temporary DMG..."
hdiutil create -volname "${VOLUME_NAME}" \
    -srcfolder "${DMG_DIR}" \
    -ov -format UDRW \
    "${BUILD_DIR}/${DMG_TEMP_NAME}"

# Mount the temporary DMG
echo "Mounting temporary DMG..."
MOUNT_DIR=$(hdiutil attach -readwrite -noverify -noautoopen "${BUILD_DIR}/${DMG_TEMP_NAME}" | grep Volumes | awk '{print $3}')

# Optional: Set custom icon and background
# This would require additional icon files and AppleScript

# Set the window appearance (optional, requires AppleScript)
# We'll keep it simple for now

# Unmount the temporary DMG
echo "Unmounting temporary DMG..."
hdiutil detach "${MOUNT_DIR}"

# Convert to compressed final DMG
echo "Creating final compressed DMG..."
hdiutil convert "${BUILD_DIR}/${DMG_TEMP_NAME}" \
    -format UDZO \
    -o "${BUILD_DIR}/${DMG_NAME}"

# Clean up temporary files
rm -f "${BUILD_DIR}/${DMG_TEMP_NAME}"
rm -rf "${DMG_DIR}"

echo "✅ DMG installer created at ${BUILD_DIR}/${DMG_NAME}"

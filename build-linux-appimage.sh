#!/bin/bash
# Packages a Linux build as an AppImage with GTK and its other libraries into build/, for the
# machine's own architecture. Build the binary first with ./build.sh.
#
#   WIGGLET_VERSION=1.2.3 ./build-linux-appimage.sh
#
# The AppImage runs on systems at least as new as the one that supplies the libraries, so this
# runs in a Debian 12 container, which needs Docker. Inside one it is called with --in-container.
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${WIGGLET_VERSION:-dev}"
BINARY="${WIGGLET_BINARY:-dist/small/wigglet}"
if [ ! -f "$BINARY" ]; then
    echo "Error: binary $BINARY not found. Please run ./build.sh first." >&2
    exit 1
fi

if [ "${1:-}" != --in-container ]; then
    mkdir -p build
    exec docker run --rm -v "$PWD:/src" -w /src \
        -e WIGGLET_VERSION="$VERSION" -e WIGGLET_BINARY="$BINARY" -e OWNER="$(id -u):$(id -g)" \
        debian:12 ./build-linux-appimage.sh --in-container
fi

LINUXDEPLOY_VERSION=1-alpha-20251107-1
GTK_PLUGIN_COMMIT=87d45fbe85bfcb31d885c4c66baba34b26443997
GTK_PLUGIN_SHA256=2e5ca25dd35816e963f37f4e98479c928eea841dc75aed1314cb6cccee136207
APPIMAGETOOL_VERSION=1.9.1
RUNTIME_VERSION=20251108
ARCH="$(uname -m)"
case "$ARCH" in
    x86_64)
        LINUXDEPLOY_SHA256=c20cd71e3a4e3b80c3483cef793cda3f4e990aca14014d23c544ca3ce1270b4d
        APPIMAGETOOL_SHA256=ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0
        RUNTIME_SHA256=2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d ;;
    aarch64)
        LINUXDEPLOY_SHA256=620095110d693282b8ebeb244a95b5e911cf8f65f76c88b4b47d16ae6346fcff
        APPIMAGETOOL_SHA256=f0837e7448a0c1e4e650a93bb3e85802546e60654ef287576f46c71c126a9158
        RUNTIME_SHA256=00cbdfcf917cc6c0ff6d3347d59e0ca1f7f45a6df1a428a0d6d8a78664d87444 ;;
    *) echo "Error: unsupported architecture $ARCH" >&2; exit 1 ;;
esac

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends \
    ca-certificates curl file dpkg-dev pkg-config desktop-file-utils \
    libgtk-3-dev librsvg2-dev libxtst6 libayatana-appindicator3-1 >/dev/null

TOOLS="$(mktemp -d)"
trap 'rm -rf "$TOOLS"' EXIT

# fetch NAME URL SHA256
fetch() {
    curl -fsSL --retry 3 -o "$TOOLS/$1" "$2"
    echo "$3  $TOOLS/$1" | sha256sum -c --quiet
    chmod +x "$TOOLS/$1"
}
GITHUB=https://github.com
fetch linuxdeploy "$GITHUB/linuxdeploy/linuxdeploy/releases/download/$LINUXDEPLOY_VERSION/linuxdeploy-$ARCH.AppImage" "$LINUXDEPLOY_SHA256"
fetch linuxdeploy-plugin-gtk.sh "https://raw.githubusercontent.com/linuxdeploy/linuxdeploy-plugin-gtk/$GTK_PLUGIN_COMMIT/linuxdeploy-plugin-gtk.sh" "$GTK_PLUGIN_SHA256"
fetch appimagetool "$GITHUB/AppImage/appimagetool/releases/download/$APPIMAGETOOL_VERSION/appimagetool-$ARCH.AppImage" "$APPIMAGETOOL_SHA256"
fetch runtime "$GITHUB/AppImage/type2-runtime/releases/download/$RUNTIME_VERSION/runtime-$ARCH" "$RUNTIME_SHA256"

# Containers have no FUSE to mount the tools' own AppImages with.
export APPIMAGE_EXTRACT_AND_RUN=1
APPDIR="$TOOLS/Wigglet.AppDir"
install -Dm755 "$BINARY" "$APPDIR/usr/bin/wigglet"
for program in xdg-open gsettings; do
    install -Dm755 packaging/linux/appimage/host-program "$APPDIR/launcher/$program"
done
install -Dm644 packaging/linux/appimage/environment.sh "$APPDIR/apprun-hooks/0-environment.sh"
install -Dm644 LICENSE "$APPDIR/usr/share/licenses/wigglet/LICENSE"
export DEPLOY_GTK_VERSION=3 LINUXDEPLOY="$TOOLS/linuxdeploy" NO_STRIP=1
PATH="$TOOLS:$PATH" "$TOOLS/linuxdeploy" --appdir "$APPDIR" --plugin gtk \
    --executable "$APPDIR/usr/bin/wigglet" \
    --desktop-file packaging/linux/wigglet.desktop \
    --icon-file packaging/linux/wigglet.svg

OUT="build/Wigglet-$VERSION-$ARCH.AppImage"
ARCH="$ARCH" "$TOOLS/appimagetool" --no-appstream --runtime-file "$TOOLS/runtime" "$APPDIR" "$OUT"
chown "${OWNER:-0:0}" "$OUT"
echo "Created $OUT"

#!/bin/bash
# Packages a Linux build as .deb, .rpm and .pkg.tar.zst into build/, for the machine's own
# architecture. Build the binary first with ./build.sh.
#
#   WIGGLET_VERSION=1.2.3 ./build-linux-packages.sh
set -euo pipefail
cd "$(dirname "$0")"

NFPM_VERSION=2.49.2
VERSION="${WIGGLET_VERSION:-dev}"
export PKG_BINARY="${WIGGLET_BINARY:-dist/small/wigglet}"
# Package versions must start with a number; this one sorts before every release.
[ "$VERSION" = dev ] && VERSION=0.0.0-dev
export PKG_VERSION="$VERSION"

case "$(uname -m)" in
    x86_64)
        export PKG_ARCH=amd64
        NFPM_HOST=x86_64
        NFPM_SHA256=494554fc9105c0bcea5c5e8e6cb9b4ac155ff5b22f27501c9e9e8d8803ca1c15 ;;
    aarch64)
        export PKG_ARCH=arm64
        NFPM_HOST=arm64
        NFPM_SHA256=c8fbda66464c76d0dff238ac6edbca5d818c14b333a10611f7dd9a492b7cefde ;;
    *) echo "Error: unsupported architecture $(uname -m)" >&2; exit 1 ;;
esac
if [ ! -f "$PKG_BINARY" ]; then
    echo "Error: binary $PKG_BINARY not found. Please run ./build.sh first." >&2
    exit 1
fi

TOOLS="$(mktemp -d)"
trap 'rm -rf "$TOOLS"' EXIT
curl -fsSL --retry 3 -o "$TOOLS/nfpm.tar.gz" \
    "https://github.com/goreleaser/nfpm/releases/download/v$NFPM_VERSION/nfpm_${NFPM_VERSION}_Linux_$NFPM_HOST.tar.gz"
echo "$NFPM_SHA256  $TOOLS/nfpm.tar.gz" | sha256sum -c --quiet
tar -xzf "$TOOLS/nfpm.tar.gz" -C "$TOOLS" nfpm

mkdir -p build
for packager in deb rpm archlinux; do
    "$TOOLS/nfpm" package --config packaging/linux/nfpm.yaml --packager "$packager" --target build/
done

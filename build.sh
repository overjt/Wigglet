#!/bin/bash
# Builds the release binaries: `wigglet` and `wigglet-bench`, for speed (`--opt 3`) into
# dist/speed and for size (`--opt z`) into dist/small.
#
#   WIGGLET_VERSION=1.2.3 ./build.sh [speed|small|all] [wigglet|wigglet-bench|all]
#
# Set BLOOD_TARGET to a target such as linux-x64 to build for another platform.
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${WIGGLET_VERSION:-dev}"
FLAVORS="${1:-all}"
PROGRAMS="${2:-all}"
[ "$FLAVORS" = all ] && FLAVORS="speed small"
[ "$PROGRAMS" = all ] && PROGRAMS="wigglet wigglet-bench"
if [[ ! "$VERSION" =~ ^[0-9A-Za-z.+_-]+$ ]]; then
    echo "Error: invalid version '$VERSION'" >&2
    exit 1
fi

# Blood has no compile-time definitions, so the version goes into a staged copy of the sources and
# the working tree stays as it is.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R package.blood package.lock src "$STAGE/"
printf 'namespace wigglet\n\npub const BUILD_VERSION: str = "%s"\n' "$VERSION" > "$STAGE/src/version.blood"

TARGET_ARGS=()
EXT=""
if [ -n "${BLOOD_TARGET:-}" ]; then
    TARGET_ARGS=(--target "$BLOOD_TARGET")
    case "$BLOOD_TARGET" in windows*|*-windows-*) EXT=".exe" ;; esac
elif [ "${OS:-}" = Windows_NT ]; then
    EXT=".exe"
fi

# The oldest macOS that Blood 0.0.28 can target; build-macos-app.sh declares the same.
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.4}"

OUT="$PWD/dist"
for flavor in $FLAVORS; do
    case "$flavor" in
        speed) OPT=3 ;;
        small) OPT=z ;;
        *) echo "Error: unknown flavor '$flavor' (speed, small or all)" >&2; exit 1 ;;
    esac
    mkdir -p "$OUT/$flavor"
    for program in $PROGRAMS; do
        case "$program" in
            wigglet) ENTRY=wigglet.main ;;
            wigglet-bench) ENTRY=wigglet.bench.main ;;
            *) echo "Error: unknown program '$program'" >&2; exit 1 ;;
        esac
        (cd "$STAGE" && blood build "$ENTRY" --release --opt "$OPT" --lto full \
            ${TARGET_ARGS[@]+"${TARGET_ARGS[@]}"} -o "$OUT/$flavor/$program$EXT")
    done
done

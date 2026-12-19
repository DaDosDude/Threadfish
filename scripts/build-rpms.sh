#!/bin/sh
# Build the Threadfish release RPM with the Sailfish SDK (aarch64; other
# architectures through ARCHES).
#
#   scripts/build-rpms.sh                 # newest installed release per arch
#   SFOS_RELEASE=5.2.0.22 scripts/build-rpms.sh
#   ARCHES="aarch64 armv7hl i486" scripts/build-rpms.sh
#
# Installed build targets: sfdk tools list
# Output: dist/harbour-threadfish-<version>-<release>.<arch>.rpm
set -e

SFOS_RELEASE=${SFOS_RELEASE:-}
ARCHES=${ARCHES:-aarch64}
HERE=$(cd "$(dirname "$0")/.." && pwd)

command -v sfdk >/dev/null 2>&1 || { echo "sfdk not found: install the Sailfish SDK and put sfdk on PATH" >&2; exit 1; }

mkdir -p "$HERE/dist"
TARGETS=$(sfdk tools list 2>/dev/null | grep -o 'SailfishOS-[0-9][0-9.]*-[A-Za-z0-9_]*' | sort -u)
for arch in $ARCHES; do
    if [ -n "$SFOS_RELEASE" ]; then
        target="SailfishOS-$SFOS_RELEASE-$arch"
        echo "$TARGETS" | grep -qx "$target" || target=""
    else
        # newest installed release for this architecture
        target=$(echo "$TARGETS" | grep -- "-$arch\$" | sort -t- -k2,2V | tail -n 1)
    fi
    if [ -z "$target" ]; then
        echo "Skipping $arch: no matching build target installed (sfdk tools list)" >&2
        continue
    fi
    echo "==> $target"
    # Shadow build per architecture so the targets don't share objects.
    build="$HERE/build-$arch"
    rm -rf "$build"
    mkdir -p "$build"
    (cd "$build" && sfdk config --session "target=$target" && sfdk build "$HERE")
    cp "$build"/RPMS/*.rpm "$HERE/dist/"
done

echo
ls -1 "$HERE/dist"/*.rpm

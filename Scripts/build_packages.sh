#!/bin/bash
# Build each requested edition from source in an independent staging tree.
set -euo pipefail
umask 022
export COPYFILE_DISABLE=1
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
if ! command -v python3 >/dev/null 2>&1; then
    echo "python3 is required to validate CHANGELOG.md before building." >&2
    exit 1
fi
python3 "$root/Scripts/changelog.py" --check
export THEOS="${THEOS:-$HOME/theos-roothide}"
if [[ ! -f "$THEOS/vendor/mod/roothide/package/deb.mk" ]]; then
    echo "Set THEOS to a roothide-theos checkout." >&2
    exit 1
fi
# The project Makefile shares giveMeRoot/bin between builds.
lock="$root/out/.release-build.lock"
mkdir -p "$root/out"
if ! mkdir "$lock"; then
    echo "Another release build holds $lock" >&2
    exit 1
fi
work=
trap '[[ -z "$work" ]] || rm -rf "$work"; rmdir "$lock"' EXIT
work=$(mktemp -d "${TMPDIR:-/tmp}/sileo-release.XXXXXX")
if [[ $# -eq 0 ]]; then set -- rootful rootless roothide; fi
for scheme in "$@"; do
    case "$scheme" in
        rootful) arch=iphoneos-arm ;;
        rootless) arch=iphoneos-arm64 ;;
        roothide) arch=iphoneos-arm64e ;;
        *) echo "Unknown package scheme: $scheme" >&2; exit 2 ;;
    esac
    tree=$(mktemp -d "$work/$scheme.XXXXXX")
    mkdir -p "$tree/derived" "$tree/project"
    if [[ -n "${SILEO_SOURCE_PACKAGES:-}" ]]; then
        cp -R "$SILEO_SOURCE_PACKAGES" "$tree/derived/SourcePackages"
    fi
    payload="$tree/project/layout"
    make -B stage SILEO_PLATFORM="$arch" PREFIX= SILEOTMP="$tree/derived" SILEO_STAGE_DIR="$payload" V=1
    "$root/Scripts/package_release.sh" "$payload" "$tree/project" "$root/out" "$scheme"
done

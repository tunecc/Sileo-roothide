#!/bin/bash
# Build the RootHide edition with Xcode and package it with the native Theos scheme.
set -euo pipefail
umask 022
export COPYFILE_DISABLE=1
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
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
mkdir -p "$work/derived" "$work/project"
# Seed resolved Swift sources only. Build products and staging are fresh on every run.
if [[ -n "${SILEO_SOURCE_PACKAGES:-}" ]]; then
    cp -R "$SILEO_SOURCE_PACKAGES" "$work/derived/SourcePackages"
fi
arch=iphoneos-arm64e
payload="$work/project/layout"
make -B stage SILEO_PLATFORM="$arch" SILEOTMP="$work/derived" SILEO_STAGE_DIR="$payload" V=1
"$root/Scripts/package_roothide.sh" "$payload" "$work/project" "$root/out"

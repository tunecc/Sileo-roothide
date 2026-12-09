#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
engine="$here/../../Sileo/Contrib/RootHidePatcher"
destination=$1
libexec=${2:?Expected the staged bootstrap libexec directory}
mkdir -p "$destination" "$libexec"
cp "$engine"/{LICENSE,archive.sh,patch.sh,signing.sh} "$destination/"
for name in install_name_tool otool; do
    tool="$libexec/$name"
    cp "$engine/cctools/$name" "$tool"
    python3 "$here/optional-xar.py" "$tool"
    ldid -S -M "$tool"
done
# Bootstrap tools resolve their libraries through this directory-local link.
ln -sfn / "$libexec/.jbroot"
xcrun --sdk iphoneos clang++ -std=c++17 -Os -arch arm64 -miphoneos-version-min=12.0 \
    -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" "$here/main.cpp" -larchive -o "$destination/archive-reader"
ldid -S "$destination/archive-reader"

xcrun --sdk iphoneos clang -Os -arch arm64 -miphoneos-version-min=12.0 \
    -fobjc-arc "$here/plist-to-xml.m" -framework Foundation -o "$destination/plist-to-xml"
ldid -S "$destination/plist-to-xml"

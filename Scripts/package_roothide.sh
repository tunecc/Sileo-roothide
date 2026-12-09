#!/bin/bash
# Finalize a freshly built native RootHide staging tree; called by build_packages.sh.
set -euo pipefail
umask 022
export COPYFILE_DISABLE=1
root=$(cd "$(dirname "$0")/.." && pwd)
payload=${1:?Expected Xcode staging tree}
project=${2:?Expected private Theos project directory}
out=${3:?Expected output directory}
[[ "$payload" == "$project/layout" && -n "$project" ]]
app="$payload/Applications/Sileo.app"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Info.plist")
dpkg --validate-version "$version"
arch=iphoneos-arm64e
id=org.tune.sileo
# RootHide runs on modern iOS. The setuid relay is only used on pre-iOS 13.
rm -f "$app/giveMeRoot"
rm -rf "$app/Down_Down.bundle/DownView (macOS).bundle"
find "$payload" -type d -name __MACOSX -prune -exec rm -rf {} +
find "$payload" -type f \( -name .DS_Store -o -name '._*' \) -delete
mkdir -p "$payload/DEBIAN"
cp "$root/layout/DEBIAN/triggers" "$payload/DEBIAN/triggers"
sed 's#@@SILEO_APP_PATH@@#/Applications/Sileo.app#g' "$root/layout/DEBIAN/postinst.in" > "$payload/DEBIAN/postinst"
cp "$root/layout/DEBIAN/prerm" "$payload/DEBIAN/prerm"
deps="firmware (>= 15.0), coreutils (>= 8.30-1), dpkg (>= 1.19.4-1), apt (>= 1.8.2), libzstd1, $(cat "$root/Tools/PackageArchive/depends")"
sed -e "s/@@PACKAGE_ID@@/$id/" -e 's/@@PACKAGE_NAME@@/Sileo/' \
    -e "s/@@MARKETING_VERSION@@/$version/" -e 's/@@DEB_ARCH@@/iphoneos-arm/' \
    -e 's#@@ICON@@#https://getsileo.app/img/icon.png#' -e "s/@@DEB_DEPENDS@@/$deps/" \
    "$root/layout/DEBIAN/control.in" > "$project/control"
printf 'Conflicts: org.coolstar.sileo\nReplaces: org.coolstar.sileo\nProvides: org.coolstar.sileo (= %s)\n' "$version" >> "$project/control"
find "$payload" -type d -exec chmod 755 {} +
find "$payload" -type f -exec chmod 644 {} +
chmod 755 "$payload/DEBIAN/"{postinst,prerm} "$app/Sileo" "$app/RootHidePatcher/"{archive-reader,plist-to-xml} "$payload/usr/libexec/sileo-conversion/"{otool,install_name_tool}
# Optimize resources before sealing the bundle. Theos skips binary plists on its final pass.
"$THEOS/bin/convert_xml_plist.sh" -D "$payload"
for binary in "$payload/usr/libexec/sileo-conversion/"{otool,install_name_tool} "$app/RootHidePatcher/"{archive-reader,plist-to-xml}; do
    ldid -e "$binary" > "$project/entitlements.plist"
    python3 - "$project/entitlements.plist" <<'PY'
import plistlib, sys
from pathlib import Path
p = Path(sys.argv[1])
rights = plistlib.loads(p.read_bytes()) if p.stat().st_size else {}
for key in ("platform-application", "com.apple.private.security.no-sandbox",
            "com.apple.private.security.storage.AppBundles", "com.apple.private.security.storage.AppDataContainers"):
    rights[key] = True
p.write_bytes(plistlib.dumps(rights))
PY
    ldid "-S$project/entitlements.plist" "$binary"
done
codesign --force --sign - --timestamp=none --generate-entitlement-der \
    --entitlements "$root/Sileo/Entitlements.entitlements" "$app"
cat > "$project/Makefile" <<'MAKE'
TARGET = iphone:clang:latest:15.0
include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/null.mk
MAKE
cat > "$project/build-deb" <<'PACK'
#!/bin/sh
exec dpkg-deb --root-owner-group "$@"
PACK
chmod 755 "$project/build-deb"
make -C "$project" clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide \
    _THEOS_PLATFORM_DPKG_DEB="$project/build-deb" _THEOS_PLATFORM_DPKG_DEB_COMPRESSION=xz
deb="$project/packages/${id}_${version}_${arch}.deb"
test "$(dpkg-deb -f "$deb" Package)" = "$id"
test "$(dpkg-deb -f "$deb" Version)" = "$version"
test "$(dpkg-deb -f "$deb" Architecture)" = "$arch"
test "$(dpkg-deb -f "$deb" Installed-Size)" -gt 0
check="$project/verify"
dpkg-deb -R "$deb" "$check"
codesign --verify --strict "$check/Applications/Sileo.app"
"$root/Scripts/verify_release.py" "$deb" "$check" "$version"
dest="$out/Sileo_${version}_roothide_arm64e.deb"
mkdir -p "$out"
pending=$(mktemp "$out/.release.XXXXXX")
trap 'rm -f "$pending"' EXIT
cp "$deb" "$pending"
chmod 644 "$pending"
mv -f "$pending" "$dest"
printf '%s\n' "$dest"

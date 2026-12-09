#!/bin/bash
set -eu
set -o pipefail
directory=$(cd "$(dirname "$0")" && pwd)
case "$1" in
    fields) dpkg-deb --ctrl-tarfile "$2" | "$directory/archive-reader" fields ;;
    inspect)
        dpkg-deb --ctrl-tarfile "$2" | "$directory/archive-reader" control
        dpkg-deb --fsys-tarfile "$2" | "$directory/archive-reader" data
        ;;
    build)
        tree=$2
        output=$3
        temp=$(mktemp -d "$(dirname "$output")/packing.XXXXXX")
        trap 'rm -rf -- "$temp"' EXIT
        cd "$temp"
        # dpkg's tar provider on RootHide is GNU tar. macOS tests use gtar.
        tar=tar
        if [[ $(uname -s) == Darwin ]] && command -v gtar >/dev/null; then tar=gtar; fi
        mirror=./var/mobile/Library/pkgmirror
        "$tar" --numeric-owner --owner=0 --group=0 -C "$tree/DEBIAN" -cf control.tar .
        "$tar" --numeric-owner --owner=0 --group=0 -C "$tree" --exclude=./DEBIAN --exclude="$mirror" -cf data.tar .
        if [[ -d "$tree/$mirror" ]]; then
            "$tar" --numeric-owner --owner=501 --group=501 -C "$tree" -rf data.tar "$mirror"
        fi
        # dpkg accepts uncompressed tar members on minimal bootstraps.
        members=(debian-binary control.tar data.tar)
        if command -v gzip >/dev/null; then
            gzip control.tar data.tar
            members=(debian-binary control.tar.gz data.tar.gz)
        fi
        printf '2.0\n' > debian-binary
        {
            printf '!<arch>\n'
            for member in "${members[@]}"; do
                size=$(wc -c < "$member")
                printf '%-16s%-12d%-6d%-6d%-8s%-10d\x60\n' "$member/" 0 0 0 100644 "$size"
                cat "$member"
                if ((size % 2)); then printf '\n'; fi
            done
        } > package.deb
        ln package.deb "$output"
        ;;
    *) exit 2 ;;
esac

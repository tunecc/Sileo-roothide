#!/bin/bash
# Run against an extracted RootHide Debian package on the build host.
set -euo pipefail
root=${1:?Expected an extracted package directory}
tools="$root/usr/libexec/sileo-conversion"
[[ ! -e "$tools/strings" && $(readlink "$tools/.jbroot") == / ]]
for name in otool install_name_tool; do
    [[ -x "$tools/$name" ]]
    otool -l "$tools/$name" | awk '
        $1 == "cmd" { cmd = $2 }
        $1 == "name" && $2 == "@rpath/libxar.1.dylib" { seen++; weak = cmd == "LC_LOAD_WEAK_DYLIB" }
        END { exit !(seen == 1 && weak) }'
    diff <(ldid -e "$tools/$name") <(ldid -e "$(dirname "$0")/../Sileo/Contrib/RootHidePatcher/cctools/$name")
done

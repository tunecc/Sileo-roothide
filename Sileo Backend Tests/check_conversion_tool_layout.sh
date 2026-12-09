#!/bin/bash
# Run against an extracted RootHide Debian package on the build host.
set -euo pipefail
root=${1:?Expected an extracted package directory}
tools="$root/usr/libexec/sileo-conversion"
[[ ! -e "$tools/strings" && $(readlink "$tools/.jbroot") == / ]]
for name in otool install_name_tool; do
    [[ -x "$tools/$name" ]]
    cmp "$tools/$name" "$(dirname "$0")/../Sileo/Contrib/RootHidePatcher/cctools/$name"
done

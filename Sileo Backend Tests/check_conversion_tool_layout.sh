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
    python3 - "$tools/$name" "$(dirname "$0")/../Sileo/Contrib/RootHidePatcher/cctools/$name" <<'PYTHON'
import plistlib, subprocess, sys
def entitlements(path):
    return plistlib.loads(subprocess.check_output(["ldid", "-e", path]))
shipped, original = map(entitlements, sys.argv[1:])
assert original.items() <= shipped.items(), "cctools entitlements lost during packaging"
PYTHON
done

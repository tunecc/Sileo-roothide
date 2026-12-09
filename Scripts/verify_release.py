#!/usr/bin/env python3
"""Inspect final Debian streams and the extracted native release payload."""
import plistlib
import subprocess
import sys
import tarfile
from pathlib import Path, PurePosixPath

package, extracted, version = sys.argv[1:4]
scheme = sys.argv[4] if len(sys.argv) > 4 else "roothide"
root = Path(extracted)
prefix = root / "var/jb" if scheme == "rootless" else root
app = prefix / "Applications/Sileo.app"


def require(ok, message):
    if not ok:
        raise SystemExit(message)


for stream in ("--ctrl-tarfile", "--fsys-tarfile"):
    with subprocess.Popen(["dpkg-deb", stream, package], stdout=subprocess.PIPE) as proc:
        with tarfile.open(fileobj=proc.stdout, mode="r|") as tar:
            for item in tar:
                path = PurePosixPath(item.name)
                require(not path.is_absolute() and ".." not in path.parts, item.name)
                require(not any(p in (".DS_Store", "__MACOSX") or p.startswith("._") for p in path.parts), item.name)
                require((item.uid, item.gid) == (0, 0), item.name)
                if item.issym():
                    require(scheme == "roothide" and str(path) == "usr/libexec/sileo-conversion/.jbroot" and item.linkname == "/", item.name)
                else:
                    require(item.isdir() or item.isfile(), item.name)
                    require(item.mode in ((0o755,) if item.isdir() else (0o644, 0o755)), item.name)
                if stream == "--fsys-tarfile" and path.parts:
                    if scheme == "rootless":
                        require(path.parts in (("var",), ("var", "jb")) or
                                path.parts[:3] == ("var", "jb", "Applications"), item.name)
                    else:
                        require(path.parts[0] in ("Applications", "usr"), item.name)
        require(proc.wait() == 0, "Cannot inspect Debian archive")

with (app / "Info.plist").open("rb") as fp:
    info = plistlib.load(fp)
require(info["CFBundleShortVersionString"] == version, "App version mismatch")
require(info["CFBundleIdentifier"] == "org.coolstar.SileoStore", "App identity mismatch")
tools = root / "usr/libexec/sileo-conversion"
required = ("platform-application", "com.apple.private.security.no-sandbox",
            "com.apple.private.security.storage.AppBundles", "com.apple.private.security.storage.AppDataContainers")
binaries = [app / info["CFBundleExecutable"]]
if scheme == "roothide":
    binaries.extend([app / "RootHidePatcher/archive-reader", app / "RootHidePatcher/plist-to-xml",
                     tools / "otool", tools / "install_name_tool"])
for binary in binaries:
    require(binary.stat().st_mode & 0o111, str(binary))
    rights = plistlib.loads(subprocess.check_output(["ldid", "-e", binary]))
    require(all(rights.get(key) is True for key in required), f"Missing entitlements: {binary}")
libs = subprocess.check_output(["otool", "-L", app / info["CFBundleExecutable"]], text=True)
if scheme == "roothide":
    require("@loader_path/.jbroot/usr/lib/libroothide.dylib" in libs, "Missing native RootHide link")
else:
    require("libroothide" not in libs, "Unexpected RootHide link")
    commands = subprocess.check_output(["otool", "-l", binaries[0]], text=True)
    if scheme == "rootless":
        require("path /var/jb/usr/lib (" in commands, "Missing rootless rpath")
    else:
        require("path /usr/lib (" in commands, "Missing rootful rpath")
        require(".jbroot" not in commands and "/var/jb" not in commands, "Unexpected rootful load path")

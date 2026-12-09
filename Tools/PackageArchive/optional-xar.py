"""Weak-link the unused xar dependency of the two bundled arm64 cctools.

Keep dylib ordinals and all other load commands intact. Reject a replacement
tool with a direct xar import so it cannot ship with an unsatisfied symbol.
"""
import pathlib
import struct
import subprocess
import sys

path = pathlib.Path(sys.argv[1])
imports = subprocess.check_output(["xcrun", "dyld_info", "-imports", path], text=True)
if "libxar" in imports.lower() or "_xar_" in imports:
    raise SystemExit(f"{path}: references xar symbols")

data = bytearray(path.read_bytes())
magic, cpu, _, _, count, cmd_bytes = struct.unpack_from("<6I", data)
if (magic, cpu) != (0xfeedfacf, 0x0100000c):
    raise SystemExit(f"{path}: expected a thin arm64 executable")
offset = 32
matches = []
for _ in range(count):
    cmd, size = struct.unpack_from("<II", data, offset)
    end = offset + size
    if size < 8 or end > min(len(data), 32 + cmd_bytes):
        raise SystemExit(f"{path}: malformed Mach-O load command")
    if cmd == 0xc:  # LC_LOAD_DYLIB
        name_offset, = struct.unpack_from("<I", data, offset + 8)
        name = data[offset + name_offset:end].split(b"\0", 1)[0]
        if name == b"@rpath/libxar.1.dylib":
            matches.append(offset)
    offset = end
if len(matches) != 1 or offset != 32 + cmd_bytes:
    raise SystemExit(f"{path}: unexpected cctools dependency layout")
struct.pack_into("<I", data, matches[0], 0x80000018)  # LC_LOAD_WEAK_DYLIB
path.write_bytes(data)

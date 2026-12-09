"""Exercise the shipped entry point with real Debian archives, without elevation."""
import os
import pathlib
import plistlib
import shutil
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]

def setUpModule():
    global ENGINE, workspace
    workspace = tempfile.TemporaryDirectory()
    engine = pathlib.Path(workspace.name) / "engine"
    shutil.copytree(ROOT / "Sileo/Contrib/RootHidePatcher", engine)
    subprocess.run(["xcrun", "clang++", "-std=c++17", ROOT / "Tools/PackageArchive/main.cpp",
                    "-larchive", "-o", engine / "archive-reader"], check=True)
    subprocess.run(["xcrun", "clang", "-fobjc-arc", ROOT / "Tools/PackageArchive/plist-to-xml.m",
                    "-framework", "Foundation", "-o", engine / "plist-to-xml"], check=True)
    ENGINE = engine / "patch.sh"

def tearDownModule():
    workspace.cleanup()


class ConversionEngineTests(unittest.TestCase):
    def test_plist_normalization(self):
        helper = ENGINE.with_name("plist-to-xml")
        value = {"ProgramArguments": ["/var/jb/usr/bin/example"], "Flag": True}
        for fmt in (plistlib.FMT_BINARY, plistlib.FMT_XML):
            result = subprocess.run([helper], input=plistlib.dumps(value, fmt=fmt),
                                    check=True, capture_output=True)
            self.assertTrue(result.stdout.startswith(b"<?xml"))
            self.assertEqual(plistlib.loads(result.stdout), value)
        invalid = subprocess.run([helper], input=b"invalid input !", capture_output=True)
        self.assertNotEqual(invalid.returncode, 0)
        self.assertEqual(invalid.stdout, b"")

    def test_universal_signature_preserves_each_slice(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            src = root / "fixture.c"
            src.write_text("int fixture(void) { return 42; }")
            slices = []
            for arch in ("arm64", "arm64e"):
                thin = root / arch
                subprocess.run(["xcrun", "--sdk", "iphoneos", "clang", "-arch", arch,
                                "-dynamiclib", src, "-o", thin], check=True)
                entitlements = root / f"{arch}.plist"
                entitlements.write_bytes(plistlib.dumps({"fixture-architecture": arch}))
                subprocess.run(["ldid", f"-S{entitlements}", thin], check=True)
                slices.append(thin)
            universal = root / "universal.dylib"
            subprocess.run(["xcrun", "lipo", "-create", *slices, "-output", universal], check=True)
            subprocess.run(["bash", "-ec",
                            'source "$1"; snapshot_entitlements "$2" universal "$3"; '
                            'sign_preserving_entitlements "$2" "$3"',
                            "test", ENGINE.with_name("signing.sh"), universal, root], check=True)
            for arch in ("arm64", "arm64e"):
                thin = root / f"result-{arch}"
                subprocess.run(["xcrun", "lipo", universal, "-thin", arch, "-output", thin], check=True)
                actual = plistlib.loads(subprocess.check_output(["ldid", "-e", thin]))
                self.assertEqual(actual, {"fixture-architecture": arch})

    def test_package_roundtrip_without_gzip(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            tree = root / "pkg"
            (tree / "DEBIAN").mkdir(parents=True)
            (tree / "DEBIAN/control").write_text("Package: marker\nVersion: 1\nArchitecture: all\nMaintainer: QA <qa@example.invalid>\nDescription: Fixture\n")
            (tree / "marker").write_bytes(b"roundtrip")
            tools = root / "bin"
            tools.mkdir()
            for command in ("dirname", "mktemp", "uname", "gtar", "wc", "cat", "ln", "rm"):
                (tools / command).symlink_to(shutil.which(command))
            deb = root / "marker.deb"
            subprocess.run(["/bin/bash", ENGINE.with_name("archive.sh"), "build", tree, deb],
                           env={"PATH": str(tools)}, check=True)
            self.assertEqual(subprocess.check_output(["dpkg-deb", "-f", deb, "Package"], text=True).strip(), "marker")
            subprocess.run(["dpkg-deb", "-x", deb, root / "out"], check=True)
            self.assertEqual((root / "out/marker").read_bytes(), b"roundtrip")

    def test_fixed_path_scan_without_strings(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            tree = root / "pkg"
            control = tree / "DEBIAN"
            control.mkdir(parents=True)
            (control / "control").write_text("Package: scan-fixture\nVersion: 1\nArchitecture: iphoneos-arm64\nMaintainer: QA <qa@example.invalid>\nDescription: Fixture\n")
            payload = tree / "var/jb/Library/sample.dat"
            payload.parent.mkdir(parents=True)
            payload.write_bytes(b"\x00/var/jb/sample\x00")
            marker = root / "strings-called"
            scanner = root / "strings"
            scanner.write_text('#!/bin/sh\ntouch "$SCANNER_MARKER"\nexit 134\n')
            scanner.chmod(0o755)
            source, output = root / "input.deb", root / "output.deb"
            subprocess.run(["dpkg-deb", "-b", tree, source], check=True, capture_output=True)
            env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", SCANNER_MARKER=str(marker))
            result = subprocess.run(["bash", ENGINE, source, output, ""], env=env, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse(marker.exists())
            self.assertIn("Package contains a fixed /var/jb path: /Library/sample.dat", result.stdout)
            subprocess.run(["dpkg-deb", "-x", output, root / "out"], check=True)
            self.assertEqual((root / "out/Library/sample.dat").read_bytes(), payload.read_bytes())

    def test_unverified_archives_leave_no_output(self):
        for problem in ("unsupported-link", "identity-mismatch"):
            with self.subTest(problem=problem), tempfile.TemporaryDirectory() as tmp:
                root = pathlib.Path(tmp)
                tree = root / "pkg"
                (tree / "DEBIAN").mkdir(parents=True)
                (tree / "DEBIAN/control").write_text("Package: conversion-fixture\nVersion: 1\nArchitecture: iphoneos-arm64\nMaintainer: Test <a@example.org>\nDescription: Fixture\n")
                (tree / "hello").write_text("fixture")
                if problem == "unsupported-link":
                    (tree / "link").symlink_to("hello")
                source, output = root / "input.deb", root / "output.deb"
                subprocess.run(["dpkg-deb", "--root-owner-group", "-b", tree, source], check=True, capture_output=True)
                fields = subprocess.check_output(["bash", ENGINE.with_name("archive.sh"), "fields", source], text=True)
                self.assertIn("Package: conversion-fixture", fields)
                original = source.read_bytes()
                identifier = "wrong-id" if problem == "identity-mismatch" else "conversion-fixture"
                result = subprocess.run(["bash", ENGINE, source, output, "", identifier, "1", "iphoneos-arm64"], capture_output=True, text=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("metadata differs" if problem == "identity-mismatch" else "Unsupported archive entry", result.stderr)
                self.assertFalse(output.exists())
                self.assertEqual(source.read_bytes(), original)

    def test_local_import_limits_first_control_read(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            control = root / "pkg/DEBIAN"
            control.mkdir(parents=True)
            (control / "control").write_text("Package: conversion-fixture\nVersion: 1\nArchitecture: all\nMaintainer: Test <test@example.org>\nDescription: Fixture\n " + "x" * (1024 * 1024) + "\n")
            package = root / "input.deb"
            subprocess.run(["dpkg-deb", "-b", control.parent, package], check=True, capture_output=True)
            result = subprocess.run(["bash", ENGINE.with_name("archive.sh"), "fields", package], capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(b"metadata exceeds the import limit", result.stderr)
            self.assertEqual(result.stdout, b"")

    def test_mixed_case_package_identity(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            tree = root / "pkg"
            control = tree / "DEBIAN/control"
            control.parent.mkdir(parents=True)
            control.write_text("Package: com.example.MixedCase\nVersion: 1.2-Beta\nArchitecture: iphoneos-arm64\n"
                               "Maintainer: QA <qa@example.org>\nDescription: Mixed case fixture\n")
            (tree / "payload").write_text("fixture")
            source = root / "source.deb"
            subprocess.run(["dpkg-deb", "-b", tree, source], check=True, capture_output=True)
            original = source.read_bytes()
            for index, request in enumerate(("com.example.MixedCase", "com.example.mixedcase", "com.example.other")):
                with self.subTest(request=request):
                    output = root / f"out-{index}.deb"
                    result = subprocess.run(["bash", ENGINE, source, output, "AutoPatches", request, "1.2-Beta",
                                             "iphoneos-arm64"], text=True, capture_output=True)
                    if request == "com.example.other":
                        self.assertNotEqual(result.returncode, 0)
                        self.assertIn("metadata differs", result.stderr)
                        self.assertFalse(output.exists())
                    else:
                        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                        raw = subprocess.check_output(["bash", ENGINE.with_name("archive.sh"), "fields", output], text=True)
                        self.assertIn("Package: com.example.MixedCase", raw.splitlines())
                        self.assertEqual(subprocess.check_output(["dpkg-deb", "-f", output, "Package"], text=True).strip(),
                                         "com.example.mixedcase")
            self.assertEqual(source.read_bytes(), original)

    def test_modes(self):
        for arch, mode in (("iphoneos-arm", ""), ("iphoneos-arm64", ""), ("iphoneos-arm64", "AutoPatches"), ("iphoneos-arm64", "DynamicPatches")):
            with self.subTest(arch=arch, mode=mode), tempfile.TemporaryDirectory() as tmp:
                root = pathlib.Path(tmp)
                tree = root / "package"
                control = tree / "DEBIAN"
                control.mkdir(parents=True)
                (control / "control").write_text(f"Package: conversion-fixture\nVersion: 1.2\nArchitecture: {arch}\nMaintainer: Test <test@example.org>\nDescription: Conversion fixture\n")
                payload = tree / ("var/jb/Library" if arch == "iphoneos-arm64" else "Library")
                payload.mkdir(parents=True)
                (payload / "fixture.txt").write_text("fixture")
                if arch == "iphoneos-arm64":
                    (tree / ".hidden-fixture").write_text("keep")
                source, output = root / "input.deb", root / "output.deb"
                subprocess.run(["dpkg-deb", "--root-owner-group", "-b", tree, source], check=True, capture_output=True)
                original = source.read_bytes()
                result = subprocess.run(["bash", ENGINE, source, output, mode], capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertEqual(source.read_bytes(), original)
                def field(key):
                    return subprocess.check_output(["dpkg-deb", "-f", output, key], text=True).strip()
                self.assertEqual(field("Package"), "conversion-fixture")
                self.assertEqual(field("Version"), "1.2~roothide" if mode == "DynamicPatches" else "1.2")
                self.assertEqual(field("Pre-Depends"), {"": "", "AutoPatches": "rootless-compat (>= 0.9)", "DynamicPatches": "patches-conversion-fixture (= 1.2~roothide)"}[mode])
                subprocess.run(["dpkg-deb", "-x", output, root / "out"], check=True)
                if arch == "iphoneos-arm64":
                    self.assertTrue((root / "out/rootfs/.hidden-fixture").is_file())
                self.assertEqual((root / "out/Library/fixture.txt").read_text(), "fixture")


if __name__ == "__main__":
    unittest.main()

# Build evidence

The RootHide package was produced with the project Makefile, Xcode 16.4 and iOS SDK 18.5. The Debian control declares the conversion tools. The script, signing helper, archive inspector and GPL notice were extracted and compared with their sources.

The host XCTest harness passed four tests covering mode choice, version mapping and isolated source copies. The engine regression suite exercised rootful direct, rootless direct, compatibility and dynamic patch packaging, verified retention of hidden payloads, and rejected unsupported links, mismatched identity and oversized local import metadata. A separate iOS arm64 Mach-O fixture was converted on macOS and its compatibility link was checked. Device execution and runtime compatibility remain open.

Independent Build review identified queue binding, hidden payload handling, decompression bounds, retry, cleanup and cancellation issues. Follow-up review accepted five corrections and identified the initial local import as a second unbounded metadata path. The RootHide import now uses the bundled limited reader and fails if that reader is missing.

Device acceptance requires an authorized test device, a recoverable original Sileo package and a supported tweak fixture. SE reported Sileo 2.5.1-19 while this checkout builds 2.5.1-15. Neither device installation nor Patcher removal was performed. The ordinary APT confirmation UI, installed tweak behavior, clean-device case and post-removal case await physical verification.

## Revised device dependencies

The 2.5.1-15 candidate with SHA-256 b8eb6e3805d846ad523fca1993561f8d4a59b30115d46e3c4abc7d197be3a5c9 supersedes the initial Release artifact. Package inspection confirmed eight conversion-specific dependencies. The package contains the upstream arm64 cctools binaries and an arm64 bounded tar reader linked to the iOS system libarchive. Python is used by host tests only. GNU tar and gzip are used for repacking on the Debian bootstrap. The archive regression suite and the separate arm64 Mach-O host fixture passed. Dynamic loading of the embedded binaries and actual APT install counts await the user's device test.

### FT 2.0 device acceptance, conversion.4

Installed Sileo 2.5.1-15+conversion.4 on the designated iPhone and read back its dpkg version. Selecting GET on the wwg135 entry opened the internal conversion card. The repository download failed and a separate HTTP request to the advertised package URL returned 404.

Imported the cached wwg135 cn.llld.qsyy 2.0 input (SHA-256 cca2a25039d117fa139dd0f5a5b2a09b1aa628d212a0cb24efb0ab8650273e09) through Files into Sileo. GET showed conversion progress, followed by exactly one queued FT installation. Confirm displayed Installed. dpkg reported install ok installed and version 2.0, and listed the installed dylib and preference bundle. External Patcher remained installed and was not opened during conversion. This run covers local import, default compatibility conversion and install confirmation. Repository download success, post-removal operation and plugin runtime behavior require separate evidence.

### conversion.5 local release snapshot

The Release build includes the download failure heading and localized HTTP error messages. Callback checks covered 404, 503 and offline errors. On the designated iPhone, dpkg reported 2.5.1-15+conversion.5 installed, and Sileo launched in the foreground. The new error card was not visually re-tested on the device. Six engine regression tests passed when taking this snapshot. The remaining verification matrix in tasks.md stays open.

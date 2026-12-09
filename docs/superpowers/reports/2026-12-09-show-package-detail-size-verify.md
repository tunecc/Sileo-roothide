# Package detail size verification

Simulator coverage includes local archive bytes, archive metadata, invalid and missing sizes, installed KiB conversion and matching installed version and architecture. The header layout contains name, author and size in sequence. Release conversion.22 was installed and launched on the test iPhone. The user then requested value-only formatting, delivered in conversion.23 and carried into conversion.24.

<!-- comet-check-results -->

| Check | Result | Notes |
| --- | --- | --- |
| Simulator regressions | passed | 15 tests passed, including two focused size resolution tests. |
| Header order and localization | passed | Name, author and size outlets verified in vertical stack. English and both Chinese strings tables validated. |
| Release and device installation | passed | Signed conversion.22 installed on iPhone, dpkg confirmed installed version and Sileo was in the foreground. |
| Specification and whitespace | passed | OpenSpec strict validation and git diff --check passed. |

<!-- /comet-check-results -->

## Final device acceptance — conversion.24

The header displays the formatted size without a prefix, and an em dash when the size is unknown. This local release also includes the persistent description long-press provider setting and the conversion dependency changes.

On the iPhone with both plutil and libxar1 uninstalled, the shipped converter successfully converted WCRefine 2.2-2beta18. Its output DEB was extracted and contained the re-signed dylib and XML plist. The input checksum was unchanged. The user separately confirmed conversion succeeded in Sileo and authorized local archive and commit.

The conversion helper reads and writes streams opened by the bootstrap shell so it does not resolve RootHide workspace paths through Foundation. The bundled Mach-O tools weak-link xar. The DEB has no direct dependency on either removed package.

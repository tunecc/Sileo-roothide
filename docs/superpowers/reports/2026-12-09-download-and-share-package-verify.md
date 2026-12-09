# Download and share a repository package

Both package-detail buttons expose Download Package for eligible installed and uninstalled packages. The export uses the selected repository archive, checks repository authorization and archive integrity, and presents the local file to the system share sheet. Existing version actions and the ordinary installation handler remain available.

## Original GET flow and file integrity

Two iPad simulator UI runs opened the fixture's detail page. One long-pressed the header GET button. The other scrolled a long description and long-pressed GET in the navigation bar. Both selected Download Package and saved through the system Files picker. An initial navigation test used a description shorter than the viewport and could not reveal the navigation button. A scrollable fixture exercised that path.

The saved file matched the served archive byte for byte. Its SHA-256 was `34959ef51ca5358fb7bbd8d3665848e69b80adbd53811b742680f18b481947eb`. Reading the saved copy with dpkg-deb returned package `com.sileo.export-fixture`, version `1.0`, architecture `all`.

## Installed Modify and version selection

An installed status-file entry can export a repository archive with a different version. The picker tests cover descending Debian version order (1.10 before 1.9), duplicate versions, a single direct download and an empty list. The integration test starts at an installed detail controller and uses a repository package object to exercise a 404 followed by a successful retry and a system file share sheet. No installation operations were added.

Final simulator validation used the existing repository-refresh concurrency setting at one worker after the test host crashed during startup in URLManager.urlRequest while enumerating request headers. The original simulator preference was restored. On the physical device, dpkg reported install ok installed for 2.5.1-15+conversion.12 and Sileo launched in the foreground. On 2026-12-09, the user confirmed that testing the feature on this iPhone passed.

## Error handling and scope

PackageArchiveExportTests cover version-menu composition, authorization, relative URL handling, cancellation during authorization, archive ownership and integrity, an HTTP failure followed by a successful retry, and unchanged queue operation counts. The integration test used iphoneos-arm64 metadata. The independent reviewer traced access checks, cleanup, cancellation during hashing, and iPad presentation in both button positions. Four findings were addressed and the final review passed.

Automated interaction tests ran on simulators. Sharing a purchased package from a live commercial source and interrupting a large transfer on physical hardware were outside the tests. The device Release build was unsigned. The analyzer reported existing warnings in ZKSwizzle.m, outside the changed code.

<!-- comet-check-results -->

| Check | Result | Notes |
| --- | --- | --- |
| iPhone simulator, iOS 18.6 | passed | 18 tests passed, 6 archive export tests and 12 queue regression tests. |
| Local verification | passed | Three localization files linted successfully, the strict OpenSpec check and git diff --check passed. |
| Independent source review | passed | Follow-up passed for cold paid-provider discovery and deb822 source selection. |
| Release packaging and installation | passed | Installed 2.5.1-15+conversion.12, read install ok installed from device dpkg, and confirmed Sileo launched in the foreground. |
| Physical iPhone acceptance | passed | The user confirmed that the feature passed testing on the installed 2.5.1-15+conversion.12 build on 2026-12-09. |

<!-- /comet-check-results -->

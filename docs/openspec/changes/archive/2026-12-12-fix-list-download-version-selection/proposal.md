# Fix package download from list long-press menus

## Why

Long-pressing a package in a list (search results, installed, or updates), choosing Download Package, and then picking a version does not start the archive export: no progress alert appears and no share sheet is shown. The same menu on the package detail page works. The list path added in 99af2dd hands the export to the shared `PackageArchiveDownload`, whose `start()` silently returns when its presentation preconditions are not met, so a confirmed download can be dropped with no feedback. This change reproduces that flow, removes the silent drop, and records the list entry point in the archive-sharing specification.

## What Changes

- Reproduce the list long-press flow on the simulator and record the exact condition that drops the request before changing behavior.
- Make the shared archive-download presenter resolve a live presentation host after the context menu and version picker dismiss, and start the confirmed export there instead of returning silently.
- Keep the detail-page download flow, version ordering, authorization, verification, cancellation, and file cleanup unchanged.
- Cover the list host path with an automated regression test.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `package-archive-sharing`: adds the list long-press entry point as an accepted way to start the same archive download and share flow.

## Impact

- `Sileo/UI/PackageViewController/PackageButton/PackageQueueButton.swift` (`PackageArchiveDownload` presentation).
- `Sileo/UI/PackageViewController/PackageViewController.swift` (`archiveDownloadAction`).
- `Sileo/UI/PackageListViewController/PackageListViewController.swift` (list context menu wiring).
- `Sileo Backend Tests` regression coverage.
- No changes to repository formats, public APIs, or download authorization rules.

## 1. Reproduce and locate the dropped download

- [x] 1.1 Reproduce the search-list long-press → Download Package → pick a version flow on the iOS simulator with temporary diagnostics, and record which presentation precondition drops the request; remove the diagnostics afterwards.
- [x] 1.2 Add a regression test that presents the version picker, picks a version, and asserts the export starts and presents the share sheet.

## 2. Fix the list download presentation

- [x] 2.1 Replace the silent presentation precondition in `PackageArchiveDownload.start` with host resolution that waits for dismissing sheets, presents the progress alert from a live host, and presents the result on the same host.
- [x] 2.2 Keep the single-version list path, the detail-page path, authorization, verification, cancellation, and temporary-file lifetime unchanged.

## 3. Verify

- [x] 3.1 Re-run the regression test and the `Sileo Backend Tests` suite on the iPhone and iPad simulators; check the list flows (search, installed, updates) and the unchanged detail flow.

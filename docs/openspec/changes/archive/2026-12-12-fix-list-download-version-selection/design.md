---
comet_change: fix-list-download-version-selection
role: technical-design
canonical_spec: openspec
---

# Design: list long-press archive download

The acceptance scenarios live in [specs/package-archive-sharing/spec.md](specs/package-archive-sharing/spec.md). The detail-page flow already passes; only the list host is broken.

## Reproduction first

Build the simulator app with temporary diagnostics (not committed) and run the real flow: search a package, long-press a result, choose Download Package, pick a version. Record at `PackageArchiveDownload.start` and at result presentation:

- `presenter.presentedViewController` class, `isBeingDismissed`, and whether its view is in a window;
- whether the progress alert was presented;
- how far the export progressed.

The reproduction determines which precondition currently drops the request. The same diagnostics run for the detail page as a control.

## Fix direction

`PackageArchiveDownload` must not silently discard a confirmed download because of transient presentation state. Replace the `presenter.presentedViewController == nil` guard with host resolution:

1. Resolve a presentation host from the original presenter: follow `presentedViewController` while the controller is alive and not being dismissed; ignore controllers whose transition is finishing.
2. If the resolved host is not in a window yet (menu/sheet still settling), retry once on the next main-queue turn.
3. Present the progress alert on the resolved host. If no host can present because the list is gone, clear the export and stop; a visible failure is only required when a host exists.
4. Keep the resolved host for the result: after the alert dismisses, present the share sheet or failure alert on the same host when it is still visible, otherwise re-resolve from the original presenter.
5. Keep the export request object, cancellation, verification and temporary-file lifetime unchanged.

`archiveDownloadAction` continues to use the shared instance; the single-version path and the detail-page path keep their current behavior. The version picker keeps calling `onPick` from its dismissal completion.

## Test strategy

- Add a regression test that presents a `PackageVersionPicker` from a host, selects a version, and asserts `PackageArchiveDownload.start` presents the progress alert and then the share sheet (local HTTP fixture as in the existing detail test). The test exercises the dismissing-presenter path.
- Run the `Sileo Backend Tests` suite on the iPhone and iPad simulators.
- Verify the real list flow (search, installed, updates) and the unchanged detail flow in the simulator, including multi-version selection and failure.

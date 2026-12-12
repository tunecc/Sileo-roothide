---
comet_change: fix-list-download-version-selection
role: verification-report
date: 2026-12-12
base_ref: 99af2dd185f66ae96e5db885763fa44f3f95446a
---

# Verification report

## Result

PASS with documented limitations. All five tasks are complete, the new regression test fails on the pre-fix implementation and passes on the fixed implementation, and all 60 `Sileo Backend Tests` pass on the iPhone 16 and iPad Pro 11-inch (M4) iOS 18.6 simulators. The reported search-page flow now presents the progress alert and the system share sheet. No implementation/spec deviation required a user decision.

## Root cause

`PackageArchiveDownload.start` required `presenter.presentedViewController == nil` before doing anything. On the search page, `PackageListViewController` already presents its active `UISearchController`, so the guard returned silently after the user picked a version: no progress alert, no export, no share sheet. Temporary diagnostics in the simulator build recorded:

```
start export=false repo=true presenter=PackageListViewController window=true presented=Optional(<UISearchController: 0x10402ec00>) dismissing=false
```

The detail page and lists without a search controller were unaffected because their presenter had no presented controller.

## Scope

Changed files:

- `Sileo/UI/PackageViewController/PackageButton/PackageQueueButton.swift`
- `Sileo Backend Tests/PackageArchiveExportTests.swift`

Artifacts: `docs/openspec/changes/fix-list-download-version-selection/` (proposal, delta spec, design, tasks). Task authority `tasks.md` is 5/5 complete.

The fixed `start` resolves the deepest live controller in the presentation chain, retries on the next main-queue turn while a sheet is still dismissing, presents the progress alert there, and presents the share sheet or failure alert on the same host (re-resolving from the original presenter only when that host is gone). A host that cannot be resolved clears the export slot instead of blocking later attempts. The export request, cancellation, SHA-256 verification, authorization and temporary-file lifetime are unchanged.

## Spec scenario verification

Delta spec: `package-archive-sharing` → "Download a package from list long-press menus".

| Scenario | Result | Evidence |
| --- | --- | --- |
| Choosing a version starts the export | Passed | XCUITest on the iPhone 16 simulator: Search → long-press Fixture Tweak → Download Package → 2.0 → `ActivityListView` share sheet showing `com.example.fixture_2.0_iphoneos-arm.deb`. The regression test drives a real `PackageVersionPicker` selection while the search controller is presented, then observes the progress alert and the share sheet on the same host. |
| No downloadable version | Passed | `archiveDownloadAction` still omits the item when `archiveVersions` has no sections; menu composition and `canDownloadArchive` filters are unchanged. Existing menu tests pass. |
| Failure or cancellation on the list page | Passed | Cancellation sets `export` to nil and suppresses completion (`testCancelWhileAuthorizationIsPendingSuppressesCompletion`). The failure alert is presented on the resolved host; `testDetailDownloadPresentsSystemFileSharingAndReportsHTTPFailure` covers the 404 failure alert and a following successful share. |

## Checks

<!-- comet-check-results -->

| Check | Result | Notes |
| --- | --- | --- |
| Pre-fix failure evidence | passed | Restoring the HEAD implementation made testArchiveDownloadStartsWhenPresenterAlreadyShowsSearchController fail at both waits (5s progress alert, 12s share sheet) after choosing version 2.0 in PackageVersionPicker. Diagnostics before the fix showed presenter.presentedViewController was the active UISearchController. |
| Regression test with the fix (iPhone 16 / iOS 18.6) | passed | testArchiveDownloadStartsWhenPresenterAlreadyShowsSearchController presents a two-version PackageVersionPicker above the search controller, selects 2.0, observes the progress alert and share sheet, then dismisses the search controller and checks the plain-list presenter path. Passed in 3.5-6.9s. |
| Sileo Backend Tests on iPhone 16 / iOS 18.6 | passed | xcodebuild test -project Sileo.xcodeproj -scheme "Sileo (Test Handler)" -destination "platform=iOS Simulator,OS=18.6,name=iPhone 16" -derivedDataPath <patched-DerivedData> -disableAutomaticPackageResolution -only-testing:"Sileo Backend Tests": Executed 60 tests, 0 failures on the final working tree. |
| Sileo Backend Tests on iPad Pro 11-inch (M4) / iOS 18.6 | passed | Same scheme and test target on the iPad simulator: Executed 60 tests, 0 failures on the final working tree. |
| Search page long-press download end-to-end (XCUITest, iPhone 16 / iOS 18.6) | passed | Temporary XCUITest harness launched com.amywhile.sileo against a local apt fixture: Search -&gt; long-press Fixture Tweak -&gt; Download Package -&gt; 2.0 -&gt; ActivityListView share sheet containing com.example.fixture_2.0_iphoneos-arm.deb. Passed on the final product code; the pre-fix build showed no alert and no share sheet. |
| Installed/updates list presenter path | passed | The regression test dismisses the search controller and starts the export from the plain list presenter, then observes the share sheet. The installed and updates lists share this PackageListViewController path. The simulator cannot install the synthetic fixture .deb, so the installed tab itself was not exercised. |
| Detail page flow unchanged | passed | testDetailDownloadPresentsSystemFileSharingAndReportsHTTPFailure passed in both full-suite runs, including the 404 failure alert, retry, activity share presentation and iPad popover anchor assertion. Authorization, verification, cancellation and temp-file tests also passed. |
| Sileo Debug simulator build | passed | xcodebuild -project Sileo.xcodeproj -scheme Sileo -configuration Debug -destination "platform=iOS Simulator,OS=18.6,name=iPhone 16" build: BUILD SUCCEEDED. |
| OpenSpec strict validation | passed | comet classic openspec -- validate fix-list-download-version-selection --strict --json: 1 item passed, 0 failed. |
| Diff hygiene | passed | git diff --check exited 0. |
| Final integration review | not-run | review_mode is off for this hotfix, so no independent reviewer was engaged. The implementer self-review found no CRITICAL or IMPORTANT issue; the reviewed points are listed in the verification report. |

<!-- /comet-check-results -->

## TDD evidence

- With the pre-fix `PackageArchiveDownload.start` restored, `testArchiveDownloadStartsWhenPresenterAlreadyShowsSearchController` failed at both waits: 5 s progress alert and 12 s share sheet, after selecting version 2.0 in the picker.
- With the fix in place the same test passed (3.5–6.9 s across runs), including the second half that dismisses the search controller and checks the plain-list presenter path used by the installed and updates lists.
- The search-page XCUITest that had previously shown no alert and no share sheet now passes and dumps the share sheet with the fixture archive.

## Final integration review

`review_mode` is `off` for this hotfix, so no independent reviewer was engaged. The implementer self-review covered the final diff: presentation-chain traversal, dismissing/being-presented states, retry cleanup of the export slot, host reuse for the result, cancellation during presentation, and unchanged authorization/verification/temp-file behavior. No CRITICAL or IMPORTANT issue was found. The independent review check is recorded as not-run with this reason.

## Limitations and accepted deviations

- The simulator cannot install the synthetic fixture `.deb`, so the installed tab was not exercised end-to-end. The installed and updates lists use the same `PackageListViewController` context-menu path without a presented search controller; the regression test's second half executes `start` from that plain presenter state and observes the share sheet.
- The New tab uses `NewsViewController`'s own context menu, which never offered Download Package; it is outside the delta spec's search/installed/updates scope and was not changed.
- iPad verification uses the test target (including the search-host regression and the existing iPad popover anchor assertion). A manual iPad UI run was not repeated.

## Rollback

Revert the two changed files. No data migration or persistent state is involved.

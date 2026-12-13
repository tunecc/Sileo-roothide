---
comet_change: convert-upgraded-packages
role: verification-report
date: 2026-12-13
base_ref: aa02617c515b6a5dcff73327d5370d9044300d6d
---

# Verification report

## Result

PASS. The RootHide conversion gate now covers explicit upgrades, the regression test failed before the fix and passes after it, all 27 `PackageConversionTests` pass (62 in the full backend suite during Build), the RootHide package builds, and device acceptance confirmed the converted upgrade of WCRefine.

## Scope

Changed files:

- `Sileo/Backend/Download Manager/DownloadManager.swift` — extracted the eligibility predicate and included `.upgrades` for explicit installs.
- `Sileo Backend Tests/PackageConversionTests.swift` — added the upgrade-gate regression and the restricted/non-explicit rejection test.

Artifacts: `docs/openspec/changes/convert-upgraded-packages/` (proposal, delta spec for `package-conversion`, design, tasks). Task authority `tasks.md` is 6/6 complete with stable IDs.

## Spec scenario verification

The delta spec covers `package-conversion` → "Convert queued upgrades on RootHide".

| Scenario | Result | Evidence |
| --- | --- | --- |
| Upgrade an installed package with a local rootless deb | Passed | `testExplicitUpgradeAttemptsConversionOnRootHide` asserts the gate accepts `.upgrades`; device run showed `Package preparation — WCRefine, Converting package…` and the converted result installed as 2.2-2beta22 / iphoneos-arm64e. |
| Upgrade from a restricted host | Passed | `testConversionGateRejectsNonExplicitAndRestrictedInstalls` asserts restricted hosts stay false; restricted-host behavior is unchanged because the predicate is the existing condition with the queue set widened. |
| Fresh install keeps its behavior | Passed | The same test asserts `.installations` remains true; the full suite, including the prior installation-path tests, passed. |

## Checks

<!-- comet-check-results -->

| Check | Result | Notes |
| --- | --- | --- |
| PackageConversionTests (verify rerun) | passed | 27 tests passed, 0 failures, TEST SUCCEEDED (/tmp/wcrefine-verify-tests.log). |
| Full Sileo backend suite (verify rerun) | passed | 62 tests passed, 0 failures, TEST SUCCEEDED (/tmp/wcrefine-verify-full.log). |
| Diff hygiene | passed | git diff --check exited 0 on the final working tree. |
| OpenSpec strict validation | passed | comet classic openspec -- validate convert-upgraded-packages --strict reported the change is valid. |
| RootHide package artifact | passed | out/Sileo_2.5.1-17_roothide_arm64e.deb, 3,471,728 bytes, SHA256 e65fbff11efdf8deb4ab8ab2dd72eb007ed41df9dfdbf84a76407847c3dde119. |
| Device install identity | passed | dpkg reports org.tune.sileo 2.5.1-17 iphoneos-arm64e; installed binary SHA256 44a45eecdaabd947a6d456c44b5833975a5f4355120375e37f11fa90ddcd87bf matches the packaged payload. |
| Device upgrade acceptance | passed | MODIFY &gt; Upgrade on WCRefine_2.2-2beta22_016.deb showed Package preparation/Converting instead of the Not Updated alert; dpkg now reports com.qimiao.wcrefine 2.2-2beta22 iphoneos-arm64e. |
| Independent final integration review | not-run | review_mode is off for this hotfix Run; no independent review was required. Final diff was checked manually and with git diff --check. |

<!-- /comet-check-results -->

## TDD evidence

- The new `testExplicitUpgradeAttemptsConversionOnRootHide` was run against the extracted predicate with the old `.installations`-only condition and failed: `XCTAssertTrue failed` at `PackageConversionTests.swift:14` (`/tmp/wcrefine-red.log`).
- After widening the predicate to `.installations` and `.upgrades`, the test and the existing conversion tests passed (`/tmp/wcrefine-green.log`), followed by the complete backend suite (62 tests, 0 failures).

## Device acceptance

- Installed the built RootHide package on the test iPhone (iOS 17.1, roothide) over the iOS MCP service. `dpkg` reports `org.tune.sileo 2.5.1-17 iphoneos-arm64e`; the installed binary SHA256 `44a45eecdaabd947a6d456c44b5833975a5f4355120375e37f11fa90ddcd87bf` matches the packaged payload.
- Opened `WCRefine_2.2-2beta22_016.deb` in Sileo while `com.qimiao.wcrefine 2.2-2beta18` was installed, chose MODIFY → Upgrade, and observed the conversion preparation UI instead of the "Not Updated" alert. The converted package installed and `dpkg` now reports `com.qimiao.wcrefine 2.2-2beta22 iphoneos-arm64e`.
- No package was downgraded or removed. The uploaded WCRefine deb and the temporary package remain in the device upload cache.

## Independent review

`review_mode` is `off` for this hotfix Run, so no independent review was required; the final diff was checked with `git diff --check` and the change was validated with OpenSpec strict validation.

## Limitations and accepted deviations

- An earlier Frida-based attempt to push the deb directly caused a device panic/reboot before the iOS MCP route was used; it was not part of the change and no repository state depended on it. Device acceptance was completed after re-jailbreak via the MCP service.
- The conversion mode picker was observed indirectly: the queue started converting in the default Compatibility mode. Direct/Dynamic remain available through the same preparation row, but were not selected during this run.

## Rollback

Revert the two source files. No data migration or persistent state is involved; upgrades then fall back to the previous "Not Updated" notice.

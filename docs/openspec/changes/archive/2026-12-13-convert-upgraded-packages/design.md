# Design

## Context

See proposal.md — Why. The relevant current code is the RootHide gate inside `DownloadManager.add(package:queue:explicitInstall:approved:completion:)`:

```swift
if explicitInstall && queue == .installations && Bootstrap.roothide && !restricted {
    self.enqueueConversion(package, completion: completion)
} else { /* "Not Updated" alert */ }
```

`enqueueConversion` already computes the available modes (`PackageConversionMode.choices`) and, on success, `advance()` inserts the converted result into `vars.installations`, where the existing install transaction picks it up. `upgradeAll` inserts into `vars.upgrades` without calling `add`, so it is unaffected by this gate.

## Goals / Non-Goals

**Goals:**

- Route an explicit upgrade of a convertible package through the same preparation pipeline as an explicit fresh install.
- Keep the eligibility decisions (RootHide build, restricted hosts, mode availability) in one place.

**Non-Goals:**

- Do not change the conversion engine or archive handling.
- Do not make `upgradeAll` convert; it remains a bulk apt upgrade of already-installed packages.
- Do not change how the `.upgrades` queue is displayed or how converted output is queued (still `.installations`).

## Decisions

**Extend the explicit-install queue condition to include `.upgrades`.**
`queue` is the only piece of state that differs between the two user paths; everything after the gate is shared. Treating both queues identically avoids duplicating the RootHide/restricted/mode logic:
```swift
let attemptsConversion = explicitInstall
    && (queue == .installations || queue == .upgrades)
    && Bootstrap.roothide
    && !restricted
```
Alternative considered: special-case upgrades with a separate call to `enqueueConversion` in `PackageQueueButton`/`PackageCollectionViewCell`. Rejected because it would bypass the "Not Updated" fallback and split the eligibility rules across call sites.

**Keep converted output in `.installations`.**
The preparation pipeline already inserts converted results there, and installing a higher version through the install transaction performs the upgrade. This preserves the existing batch/plan logic in `queue-preparation`.

**Expose the gate as a pure predicate for tests.**
Extract the boolean into a small testable helper (e.g. static function on `DownloadManager` or `PackageConversion`) so XCTest can assert upgrade/install/restricted combinations without constructing the full `add` flow.

## Risks / Trade-offs

- [A user upgrades a package and expects the plain apt upgrade path] → Conversion options are shown only when the package is eligible (RootHide, non-restricted, non-empty modes); otherwise the previous notice still appears. Choosing Direct keeps the previous semantics.
- [Restricted-host upgrades bypass conversion] → Intentionally unchanged; they keep the existing update notice.
- [Duplicated selection between installs and upgrades] → `enqueueConversion` already deduplicates pending conversions and the queue barrier accounts for `preparationJobs`, so an upgrade and a fresh install of the same package cannot produce two runs.

## Migration Plan

Single-source change; no data migration. Rollback is reverting the gate change. Existing queued conversions and installs are unaffected.

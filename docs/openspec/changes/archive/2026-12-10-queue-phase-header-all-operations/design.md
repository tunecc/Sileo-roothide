---
comet_change: queue-phase-header-all-operations
role: technical-design
canonical_spec: openspec
archived-with: 2026-12-10-queue-phase-header-all-operations
status: final
---

# Design

## Context

See `proposal.md` and `specs/queue-preparation/spec.md` for motivation and required behavior.

The current header is a single view attached as the downloads table's `tableHeaderView`. `QueuePhaseHeader.Step` is a fixed enum whose `allCases` drives label, marker and connector creation, so the rendered sequence is always Prepare, Download, Convert, Install, Finish. `DownloadsTableViewController.updateBatchHeader()` attaches the header only when conversion preparation rows exist or `mixedBatch` is set; both are conversion-only states.

Queue batches actually contain installs/upgrades/install dependencies, uninstallations/uninstall dependencies, and optionally conversion jobs. All of them execute in one APT transaction, and per-package status callbacks arrive through `statusWork(package:status:)` into the controller's `Action` array.

`mixedBatch` already controls unrelated behavior: diagnostics visibility, auto-complete, and error handling. It must not be repurposed as the "show header" flag.

## Goals / Non-Goals

**Goals:**

- Render the header for every non-empty queue batch and only the steps that occur in that batch.
- Keep the step sequence stable while a batch runs.
- Drive the active step from actual download, conversion, installation and removal progress.
- Preserve Reduce Motion, failure rendering, accessibility values and narrow-width layout.

**Non-Goals:**

- Changing package rows, conversion preparation rows, APT arguments or per-package status subtitles.
- Introducing new queue operation types or a separate progress screen.
- Changing when the conversion header currently appears during confirmation.

## Decisions

### D1: Replace the fixed enum sequence with a dynamic step list

`QueuePhaseHeader.Step` keeps its cases (adding `.uninstall`) but stops relying on `CaseIterable` for layout. The header gains a `steps: [Step]` property; `display(...)` receives the ordered steps for the current batch and rebuilds captions, markers and connectors only when the list changes. All layout loops iterate `steps` instead of `Step.allCases`.

- Rationale: a fixed list cannot represent a three-step uninstall or an install without download/convert.
- Alternative rejected: keep five fixed columns and hide irrelevant ones. This preserves dead space and breaks the uninstall flow, which needs its own label in the Install slot.
- Alternative rejected: separate header subclasses per operation. Duplicates the layout, animation and accessibility logic.

### D2: Freeze an operation plan per confirmed batch

Add a small `QueuePhasePlan` (ordered `[Step]` plus a batch identity) computed in the controller:

1. Prepare — always.
2. Download — when at least one install/upgrade/install-dependency still needs a remote download.
3. Convert — when `preparationRows` is non-empty.
4. Install — when installs, upgrades or install dependencies are non-empty.
5. Uninstall — when uninstallations or uninstall dependencies are non-empty.
6. Finish — always.

Order is Prepare, Download, Convert, Install, Uninstall, Finish. While the user is still editing the queue, recompute the plan on each reload so added or removed packages update the steps. Once the batch is confirmed and running, freeze the plan (identified by the preparation attempt or queue session) so steps do not appear, disappear or move under the user.

- Rationale: the user asked for exactly the flows that occur; a stable list avoids layout jumps during a transaction.
- Alternative rejected: recompute every update. Download completion would remove a step and shift the row mid-animation.
- Mixed batches include both Install and Uninstall because a single APT transaction can perform both; the header reflects both.

### D3: Derive the active step from real operation state

Before installation starts, keep the existing prepare/download/convert derivation. `Download` completes when no outstanding downloads or `needsDownload` rows remain; `Convert` completes when no conversion rows and no conversion jobs remain.

During installation, use the `Action` array:

- An install-type action is complete when its `progressCounter` reaches its denominator or the completion callback marks the batch finished.
- A removal-type action is complete when its counter reaches its removal denominator or the completion callback marks the batch finished.
- `Install` is active while an install action is incomplete; `Uninstall` is active while a removal action is incomplete.
- If both are active, the step that most recently received a status callback is `current`; both become complete when their action sets drain.
- Failure marks the current step failed and stops the looping animation.

- Rationale: `Action` already tracks per-package install/removal type and status; no new APT parsing is needed.
- Alternative rejected: infer the step from localization/status strings. APT status text is not a stable contract.
- Alternative rejected: mark Install complete before Uninstall unconditionally. It would misreport a batch where removals finish first.

### D4: Separate header visibility from `mixedBatch`

Introduce a dedicated predicate: the header is visible when conversion preparation rows exist or when a confirmed batch is in progress or finished with at least one operation; it is hidden when the queue is empty or cleared. `mixedBatch` stays unchanged for diagnostics and auto-complete. Ordinary selections that have not been confirmed keep the normal queued list without a phase header, matching the spec scenarios, which start at confirmation.

For ordinary installs the header appears when the user confirms the batch, stays through download, installation and completion, and disappears when the queue is cleared. Conversion batches keep their existing behavior, including the pre-confirmation preparation view.

- Rationale: `mixedBatch` has unrelated semantics; reusing it would silently change diagnostics and auto-complete. Showing the header for an unconfirmed ordinary selection would also present stages that have not started.
- Alternative rejected: show the header only after `isInstalling` becomes true. Users would miss the Preparation and Download stages that are now part of the requested flow.

### D5: Add the Uninstall step localization

Add `Queue_StepUninstall` to the Base and Simplified Chinese string tables alongside the existing `Queue_Step*` keys. Other languages fall back to the base value until translated.

### D6: Keep the existing adaptive layout

The header's horizontal/vertical fallback keeps working with a dynamic list: column width is computed from the current step count, and it switches to a vertical list when captions do not fit or the content size category is an accessibility size. Accessibility values enumerate the current steps only.

## Test Strategy

- Extract the step composition into a pure value type (`QueuePhasePlan`) so install, download, conversion, uninstall and mixed compositions are unit-tested without a `UIViewController`.
- Represent execution progress as a small value type (`QueueExecutionState`) derived from action type and completion, and unit-test install-only, uninstall-only, interleaved and failed batches.
- Extend the existing queue header tests in `Sileo Backend Tests/` for a three-step list, a six-step list at 320 pt, accessibility values with a dynamic list, Reduce Motion and failure rendering.
- Verify controller wiring through targeted tests where the controller state can be constructed, and manually exercise an ordinary install, an uninstall, a conversion install and a mixed batch in the built app. Record the actual build and test commands and results during Build and Verify.

## Risks / Trade-offs

- [Mixed install/uninstall activity can interleave] → Show the step of the most recent status callback and mark both complete when their actions drain, rather than claiming a strict global order.
- [Plan recomputation while idle can shift layout] → Recompute only until confirmation; freeze the plan for the running batch.
- [Six steps may be cramped at 320 pt] → The existing vertical fallback and width tests cover this; add a six-step layout test.
- [Existing `mixedBatch` tests assume conversion-only visibility] → Update tests to assert both the new ordinary-batch visibility and the unchanged diagnostics/auto-complete behavior.
- [Removal progress counters may complete early or late] → Treat counters as an activity signal and use the completion callback as the final authority for the Finish step.

## Migration Plan

No data or on-disk migration. Rollback is the code revert; the header simply stops appearing for non-conversion batches.

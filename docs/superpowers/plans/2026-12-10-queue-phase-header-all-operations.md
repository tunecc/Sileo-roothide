---
change: queue-phase-header-all-operations
design-doc: docs/openspec/changes/queue-phase-header-all-operations/design.md
base-ref: f36f675d7ef9d62f3c31d38e1dd19c589a6274dd
archived-with: 2026-12-10-queue-phase-header-all-operations
---

# Implementation plan

<!-- comet-task-authority: docs/openspec/changes/queue-phase-header-all-operations/tasks.md -->

Execution configuration: autonomous / TDD / standard review. Tests come first for each logic unit; UI wiring is checked with the focused backend tests and a project build. The current working tree is clean on `main`; all writes stay in this checkout.

## 1. Dynamic header steps

<!-- comet-task-ref:8af8c804-0c47-4cbd-a7a4-8c0b74f22afd -->
<!-- comet-task-ref:6e77a835-367e-4a98-8920-89fe718dd0b3 -->

Start with a RED test that displays a three-step list and asserts only those captions exist; then add `.uninstall` and make `QueuePhaseHeader` render an ordered `steps` array. Rebuild captions, markers and connectors only when the list changes, and keep the existing adaptive horizontal/vertical layout and accessibility value. A six-step, 320 pt test and an accessibility content-size test cover the narrow layout.

Dependency: none. Constraint: do not change the animation timing, Reduce Motion behavior or accessibility traits.

<!-- comet-task-ref:2c959a12-6e57-40da-b375-c7c7a6bea087 -->

Add `Queue_StepUninstall` to the Base and Simplified Chinese string tables. Verify both tables resolve a non-empty value. Other languages fall back to Base.

## 2. Batch phase plan

<!-- comet-task-ref:c6fc8168-71b7-4aa1-9d89-369f5bb1efc8 -->

Add a pure `QueuePhasePlan` that orders Prepare, Download, Convert, Install, Uninstall and Finish and includes only the steps present in the selection. RED tests cover ordinary install, install without download, conversion, uninstall-only and mixed install/uninstall batches before the implementation.

<!-- comet-task-ref:54e8eb08-766f-48e4-9c54-a74c70dfa09a -->

Freeze the plan when the batch is confirmed and recompute it only while the queue is idle. A test drives a download completion during a running batch and asserts the step list does not change.

Dependency: the plan type from the previous task.

<!-- comet-task-ref:973596f4-b1a3-43a5-9005-7e5387158820 -->

Add `QueueExecutionState` to derive the active and completed execution step from action install/removal type and progress. Tests cover install-only, uninstall-only, interleaved mixed and failed batches. The completion callback is the final authority; counters are an activity signal only.

## 3. Header visibility and integration

<!-- comet-task-ref:25d7ca88-1ec1-4f9d-9e8f-742e835cce55 -->

Replace the conversion-only guard with the visibility predicate from D4 while leaving `mixedBatch` for diagnostics and auto-complete. Check an ordinary install, an uninstall and an empty queue. Keep conversion preparation rows visible before confirmation.

<!-- comet-task-ref:6fffb988-9b77-462a-81d7-14a0840fc7f2 -->

Wire `updateBatchHeader()` to pass the plan and execution state for every batch type. Verify an ordinary install renders Prepare/Download/Install/Finish and an uninstall renders Prepare/Uninstall/Finish. Preserve accessibility announcements and failed-step rendering.

Dependency: tasks 2.1–2.3 and 3.1.

<!-- comet-task-ref:73eb9ca2-a406-4546-bb59-9494b6e019ac -->

Run the backend test target and a project build. Record the actual commands and results. If the simulator or signing environment blocks a build, report the blocking command and still complete every runnable check; do not claim a build that did not run.

## Risks and fallback

- If removal progress counters do not reach their denominator before completion, the completion callback still closes both execution steps; tests cover the callback path.
- If six steps do not fit, the existing vertical fallback handles it; the 320 pt test prevents regressions.
- Rollback is the code revert described in the Design Doc; no data migration is involved.

## Workflow follow-up

- Verify against every scenario in the delta spec and record actual results.
- Archive after verification and the chosen delivery action are confirmed.

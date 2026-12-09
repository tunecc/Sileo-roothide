---
change: in-app-package-conversion
design-doc: docs/openspec/changes/archive/2026-12-09-in-app-package-conversion/design.md
base-ref: 28e603440ed5ea4cc3ce3175eefd4fa62840d745
---

# Implementation plan

<!-- comet-task-authority: docs/openspec/changes/archive/2026-12-09-in-app-package-conversion/tasks.md -->

## 1.1

<!-- comet-task-ref:5793720a-441a-4a0a-8e56-5dae7984dd9f -->

Audit the script, tool provenance, package layout and privileged operations before bundling. Verify isolation with malformed archives.

## 1.2

<!-- comet-task-ref:264bf2e1-c9e3-4504-9ba1-4554051bb9e5 -->

Implement a job-owned source copy and observable stages with single terminal completion. Exercise failure and retry.

## 1.3

<!-- comet-task-ref:860b4c3e-81ca-494f-84d6-83777cd7bc31 -->

Separate digest validation from cache movement. Verify identity and archive lifetime before handing local output to the queue.

## 2.1

<!-- comet-task-ref:ba63a37d-47d1-425f-a6b0-272e3f5531a5 -->

Route explicit installs into the session while preserving restricted repositories and existing compatible paths.

## 2.2

<!-- comet-task-ref:1477c128-ce60-445d-9433-04d8188966d3 -->

Start with pure architecture and companion eligibility regression tests. Bind the result and stage events to the inline view; check reduced motion.

## 3.1

<!-- comet-task-ref:c3fc89fd-adf0-47b6-b10c-7d580b8f34c4 -->

Run targeted regressions, build the supported targets and independently review extraction, execution and queue state.

## 3.2

<!-- comet-task-ref:57751548-5551-419f-a4f5-c74ae8190bb6 -->

Verify fresh and post-removal configurations with a representative package and inspect on-device UI. Record unavailable evidence explicitly.

Keep changes isolated on the worktree. A failed or cancelled conversion must leave the original and queue intact.

---
change: download-and-share-package
design-doc: docs/openspec/changes/download-and-share-package/design.md
base-ref: 4d0cb0d71e77a54c7bf7d881377bc7198ae7e535
archived-with: 2026-12-09-download-and-share-package
---
# Download Package implementation plan

<!-- comet-task-authority: docs/openspec/changes/download-and-share-package/tasks.md -->

1. Add a failing export-file test and menu coverage. Handle Get and Modify detail-page long presses. Resolve unique available archive versions from enabled sources. <!-- comet-task-ref:e49a893c-de88-4bdd-9f94-b5f5c7a78406 -->
2. Reuse repository URL overrides, download transport and hash validation. Bind cancellation to one request; keep installation state separate. <!-- comet-task-ref:b721c1d4-7a2b-4fe8-a82e-a75d1047b47b -->
3. Give each export a temporary directory with a recognizable filename. Present the system sheet from the detail page and release files after dismissal. <!-- comet-task-ref:f6a7070d-ecc2-4f50-a6bd-2bf10816c664 -->
4. Exercise detail vs shared-button behavior, installed eligibility, payment access, direct single-version export and explicit multiple-version selection in simulator tests. <!-- comet-task-ref:dfa37474-f297-4c96-95e0-6925802cdb6b -->
5. Verify bytes, file lifetime, failures, late callbacks and queue isolation; independently review changes before archive. <!-- comet-task-ref:43a317a1-a4d7-4091-8ab6-7fd438063706 -->

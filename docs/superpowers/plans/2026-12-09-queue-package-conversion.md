---
change: queue-package-conversion
design-doc: docs/openspec/changes/queue-package-conversion/design.md
base-ref: 4d2fcb3465e51b4dab4b9442a50d0f40daff9a5c
archived-with: 2026-12-09-queue-package-conversion
---

# Implementation plan

<!-- comet-task-authority: docs/openspec/changes/queue-package-conversion/tasks.md -->

## Queue selection and identity

<!-- comet-task-ref:1badbe96-2be3-49eb-b965-06aff2c3214a -->

Exercise deduplication and queue visibility before wiring confirmation.

## Prepare the batch

<!-- comet-task-ref:5db11209-65f8-44e3-95a8-e00d061e64ba -->

Use attempt tokens, isolated workspaces and a single worker. Verify cancellation and errors cannot publish stale artifacts.

## Release to APT once

<!-- comet-task-ref:12369f27-803d-4746-b748-a44bdac48a3c -->

Compare the resolved operations with the confirmed plan before starting normal downloads and APT.

## Render the native queue panel

<!-- comet-task-ref:7f19df19-25fa-4263-8fe3-def378bc1d34 -->

Use the existing sheet and counts with accessible header transitions.

## Respect logs and finish settings

<!-- comet-task-ref:6295eed9-c4b1-4d3a-bc2e-a2a6eacfd28f -->

Check saved defaults and explicit finish behavior; keep full logs accessible on errors.

## Verify the integrated build

<!-- comet-task-ref:cca49870-0204-4397-ab97-71df686cfdde -->

Run focused tests and a device build; note which hardware or accessibility cases remain unverified.

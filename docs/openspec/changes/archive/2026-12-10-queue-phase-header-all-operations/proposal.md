# Proposal

## Why

The queue's top phase header currently appears only when the confirmed batch contains package-conversion jobs. Ordinary installs and uninstalls therefore have no unified stage indicator at the top, even though they run through their own multi-step flows. Users cannot tell at a glance which stage the batch is in or what remains.

## What Changes

- Show the queue phase header for every non-empty queue batch, including ordinary installs, upgrades, uninstalls and mixed install/uninstall batches.
- Render only the steps that actually occur in the batch:
  - Prepare is always present.
  - Download appears only when at least one package needs to be downloaded.
  - Convert appears only when the batch contains conversion jobs.
  - Install appears when the batch contains installs, upgrades or install dependencies.
  - Uninstall appears when the batch contains removals or uninstall dependencies.
  - Finish is always present.
- Uninstall-only batches show Prepare → Uninstall → Finish; mixed batches show both Install and Uninstall in a stable order.
- Keep the active-step animation in the top header for every batch type, including failure and completion states, and keep the existing Reduce Motion behavior.
- Keep the header visible through preparation, download, conversion, installation/removal and completion, consistent with the current conversion-batch behavior.
- Leave per-package rows, conversion logic and APT execution unchanged.

## Non-Goals

- Redesigning per-package rows, subtitles or conversion preparation rows.
- Changing conversion behavior, APT execution or the queue's confirmation flow.
- Adding new queue operation types or a separate progress screen.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `queue-preparation`: the "Present progress and completion actions" requirement now covers all queue operations and operation-specific steps instead of conversion batches only.

## Impact

- `Sileo/UI/DownloadsViewController/DownloadsTableViewController.swift`: header visibility and phase derivation.
- `Sileo/Backend/Download Manager/QueuePhaseHeader.swift`: dynamic step list instead of the fixed five-step sequence.
- Localization strings for the uninstall step.
- Queue header tests in `Sileo Backend Tests/`.

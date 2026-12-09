# Proposal

## Why

Sileo starts conversion at the package detail screen today. A user selecting several tweaks has to wait between taps and cannot see which files are ready together.

## What Changes

Queue eligible selections immediately. On Confirm, prepare the batch, download and convert as needed, validate dependencies and install together. Show per-package progress within the queue. Keep logs behind Details and offer full-log copying on failure. Finish with the actions requested by the completed transaction.

## Capabilities

### New Capabilities

- `queue-preparation` covers batch preparation, progress, recovery and completion actions.

### Modified Capabilities

The queue takes ownership of the installed in-app conversion engine's input and output. Its conversion rules and supported formats stay the same.

## Impact

Affects the installation and local-import entry points, download manager, queue controller, progress presentation and localized strings. The target remains the existing RootHide build. New conversion modes, persistent background jobs and package format changes are outside this change.

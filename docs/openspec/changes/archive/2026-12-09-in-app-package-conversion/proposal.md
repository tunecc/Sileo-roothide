# In-app package conversion

The detail-screen conversion flow was superseded by [queue-package-conversion](../2026-12-09-queue-package-conversion/proposal.md). The queue continues to use the conversion engine introduced here. This archive preserves the original scope, build evidence and the two outstanding verification tasks.

## Why

Installing a tweak that needs RootHide conversion currently interrupts installation with a second app or an installation prompt for that app. Sileo already has the package identity and queue context needed to keep this operation on the install screen.

## What Changes

- Start conversion automatically when the user requests installation of an eligible package. Keep the ordinary queue confirmation and show inline progress. Browsing a package never starts a job.
- Support devices on which neither Patcher has ever been installed and devices from which Patcher has been removed. Deliver conversion tools through Sileo or its declared dependencies.
- Prioritize rootless compatibility by default and direct conversion for eligible inputs. Show dynamic patches only when the exact companion package for the selected version is installed or available from an enabled source.
- Show package identity, real processing stages, accessible animation and retry details in Sileo.
- Validate the derived archive and return it to the ordinary installation queue for confirmation.
- Limit the first release to the existing conversion entry point and supported packages. Standalone file management and broadening compatibility are outside this change.

## Capabilities

### New Capabilities

- `package-conversion` covers conversion, status and queue delivery within Sileo.

### Modified Capabilities

- `patcher-handoff` retires the external app selection, sharing and acquisition requirements for this flow.

## Impact

DownloadManager routing, package detail presentation, conversion tooling and local package queueing are affected. Device dependencies and output metadata must be verified on RootHide before release.

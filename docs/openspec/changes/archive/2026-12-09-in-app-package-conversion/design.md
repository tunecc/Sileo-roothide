---
comet_change: in-app-package-conversion
role: technical-design
canonical_spec: openspec
---

# In-app package conversion

## Confirmed experience

Install starts eligible conversion inside Sileo. A rootless package defaults to compatibility and an eligible rootful package uses direct conversion. Advanced retry options expose dynamic patches only for an exact installed or installable match. Final installation uses the ordinary queue confirmation.

## Implementation design

1. Bind a conversion session to the initiating install request and package identity. Preserve routing for compatible packages, tagged packages and restricted sources. Internal queue refresh events must not start conversion.
2. Separate the download operation from its modal presenter. Preserve local inputs, source URL overrides and cancellation. Extract the digest check from verifyRepoPackage so a repository archive can be checked before conversion without moving it into the APT cache. Validate the downloaded control metadata against the requested identity.
3. Package one conversion engine with Sileo, audit required tools and isolate input, intermediate files and output per job. Keep original archives intact. Run only required operations with elevated privileges. Inspect archive paths and symbolic links before privileged writes and reject malformed inputs. A failed or cancelled job cannot publish output.
4. Parse the derived archive as a local package and validate mode-specific version, ID and compatible architecture. Reuse ordinary dependency resolution and queue the local file once. Retain output until the queue takes ownership. Confirm with a fixture that installation uses these bytes rather than fetching the original from its source.
5. Present one inline status view tied to actual session events. Use the accent sweep during conversion and a fade for Reduce Motion. Show success only after queue acceptance. On failure present the specific stage and retry options. Do not automatically try alternative modes.

## Tradeoffs and verification

An external helper app would retain a second installation dependency. Copying the existing download presenter wholesale would introduce competing progress displays. Share the download and hash logic while keeping the session UI local. Test stage transitions, double taps, cancellation and stale callbacks, absent and exact companion dependencies, incorrect metadata, unsupported input and archive lifetime. Verify on RootHide hardware both after external Patcher removal and on a device without a prior installation. Check the normal queue confirmation and dependency resolution from the derived package.

## Spec patch

The user approved retaining original entitlements when repackaging. Capture entitlements before rewriting a binary and verify the signed result before queue delivery.

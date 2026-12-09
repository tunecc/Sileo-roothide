# Package conversion

## Purpose

Keep supported RootHide tweak conversion inside the installation flow and give the user an identifiable, validated local package to review.

## ADDED Requirements

### Requirement: Conversion eligibility and consent
Sileo SHALL automatically start eligible conversion from the explicit Install action without asking for a mode or separate conversion confirmation. Browsing SHALL never trigger conversion.

#### Scenario: Eligible install
- **WHEN** a selected package reaches the eligible conversion branch
- **THEN** Sileo selects compatibility for an eligible rootless input or direct conversion for an eligible rootful input, shows inline progress and proceeds to ordinary queue confirmation after validation.

#### Scenario: Existing compatibility decisions
- **WHEN** an installation qualifies for direct queueing, the tagged RootHide path, or an existing repository restriction
- **THEN** Sileo follows that path without offering the conversion card.

### Requirement: Conversion feedback
Sileo SHALL display download, conversion and verification stages as the corresponding work occurs, with an accent animation and a reduced-motion presentation.

#### Scenario: Reduced motion enabled
- **WHEN** a conversion runs with Reduce Motion enabled
- **THEN** stage text remains visible and a fade replaces the moving highlight.

#### Scenario: Conversion fails
- **WHEN** download, conversion or validation fails
- **THEN** Sileo shows the failing stage, diagnostic details and retry in the same flow, preserves any original archive and queues no output.

### Requirement: Validated local package
Sileo SHALL validate package ID, expected version and target architecture and submit the resulting local package once to the ordinary installation confirmation flow.

#### Scenario: Successful conversion
- **WHEN** the output passes validation for the user’s install request
- **THEN** the queue references the validated local archive and resolves its dependencies before installation.

#### Scenario: Concurrent or repeated request
- **WHEN** two packages have the same filename or the user taps the same conversion twice
- **THEN** one job cannot replace another job's archive or enqueue a duplicate.

### Requirement: Independent runtime and conversion modes
Sileo SHALL default eligible rootless packages to compatibility mode, offer direct conversion for supported inputs and offer only direct conversion for eligible rootful packages. Sileo SHALL display dynamic patches for eligible rootless packages only when the exact companion package is available. Its engine, tools and working files SHALL be available independently of either external Patcher.

#### Scenario: Fresh device or removed Patcher
- **WHEN** a user starts an eligible conversion after installing Sileo on a device that never had Patcher, or after removing Patcher
- **THEN** Sileo can finish conversion using its own resources and declared dependencies even when Patcher files and working directories are absent.

#### Scenario: User selects a different mode
- **WHEN** a user selects direct conversion or dynamic patches
- **THEN** the job uses the selected mode, checks the mode-specific output metadata and retains the selection if retry is needed.

#### Scenario: Required compatibility package unavailable
- **WHEN** the derived package requires a compatibility layer or matching dynamic patch package that the resolver cannot satisfy
- **THEN** Sileo identifies the missing dependency and prevents installation without directing the user to an external Patcher.

#### Scenario: Exact companion available
- **WHEN** the matching patches-<package-id> at <input-version>~roothide is installed or an installable version is present in an enabled source
- **THEN** dynamic patches appears only in expanded conversion options for the eligible rootless input, including when a newer companion version also exists.

#### Scenario: No verified match
- **WHEN** the companion is missing, only another version is available, the only source is disabled, or availability is unknown
- **THEN** the card hides dynamic patches and offers the other applicable modes.

#### Scenario: Companion availability changes
- **WHEN** a selected dynamic patch is no longer available on submission or retry
- **THEN** Sileo explains the change and lets the user select an available mode without silently changing the job.

### Requirement: Preserve executable entitlements
Conversion SHALL preserve the original entitlements of every rewritten executable. It SHALL stop before queue delivery if entitlement preservation cannot be verified.

#### Scenario: Resigning a supported binary
- **WHEN** conversion rewrites and signs a binary
- **THEN** the verified entitlements match the input, including an input with no entitlements.

#### Scenario: Unsupported signing input
- **WHEN** the signer cannot establish or preserve the original entitlements
- **THEN** the job fails with diagnostics, retains the input and queues no output.

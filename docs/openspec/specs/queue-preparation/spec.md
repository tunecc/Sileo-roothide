# queue-preparation Specification

## Purpose
TBD - created by archiving change queue-package-conversion. Update Purpose after archive.

## Requirements

### Requirement: Queue selections without starting work
Sileo SHALL queue eligible selections from supported install entry points and show their conversion status before confirmation.

#### Scenario: Select multiple packages
- **WHEN** the user selects two convertible packages and one native package, then removes one before confirming
- **THEN** no conversion has run and the queue contains exactly the remaining selections.

### Requirement: Prepare the whole batch before install
Sileo SHALL validate every required input and converted output, resolve dependencies, and start at most one install transaction for the confirmed plan.

#### Scenario: Mixed local and remote inputs
- **WHEN** the batch contains an imported deb, a remote convertible package and an ordinary package
- **THEN** local input skips downloading, ordinary input skips conversion, and installation waits for the entire resolved batch.

#### Scenario: One download returns HTTP 404
- **WHEN** another package is ready but this download fails
- **THEN** the queue identifies the package and HTTP 404, offers retry or removal and preserves completed preparation. Installation waits for a valid plan.

#### Scenario: Cancel or change a failed batch
- **WHEN** the user clears the batch or removes a failed item and confirms the new plan
- **THEN** stale callbacks cannot install the old selection and retained files belong only to the active plan.

### Requirement: Present progress and completion actions
The queue SHALL present preparation, download, conversion, installation and completion states; detailed logs SHALL be opt-in, with full diagnostic copying on failure.

#### Scenario: Several packages progress at different rates
- **WHEN** preparation is running
- **THEN** the header identifies the current phase, rows distinguish waiting, active, ready and failed items, and unknown durations never display an invented percentage.

#### Scenario: Reduce Motion is enabled
- **WHEN** a row changes stage
- **THEN** text and icons convey the same progress without moving highlights or looping animations.

#### Scenario: Installation succeeds
- **WHEN** APT requests a respring or a userspace reboot
- **THEN** show the matching immediate and deferred actions with logs collapsed. Deferring performs no restart. When no follow-up action is required, offer Done.

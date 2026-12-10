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
The queue SHALL present every stage that actually occurs in the confirmed batch, covering preparation, download, conversion, installation, removal and completion; detailed logs SHALL be opt-in, with full diagnostic copying on failure.

#### Scenario: Several packages progress at different rates
- **WHEN** preparation is running
- **THEN** the header identifies the current phase, rows distinguish waiting, active, ready and failed items, and unknown durations never display an invented percentage.

#### Scenario: Ordinary install without conversion
- **WHEN** the user confirms a batch that contains an install but no conversion jobs
- **THEN** the header shows Prepare, Download, Install and Finish, and does not show a Convert step.

#### Scenario: Install with no download
- **WHEN** every package in the confirmed batch is already available locally
- **THEN** the header omits the Download step and shows Prepare, Install and Finish.

#### Scenario: Conversion batch
- **WHEN** the confirmed batch contains at least one conversion job
- **THEN** the header shows Prepare, Download, Convert, Install and Finish.

#### Scenario: Uninstall-only batch
- **WHEN** the user confirms a batch that only removes packages
- **THEN** the header shows Prepare, Uninstall and Finish, and does not show Download, Convert or Install.

#### Scenario: Mixed install and uninstall batch
- **WHEN** the confirmed batch contains both installs and removals
- **THEN** the header shows both the Install and Uninstall steps alongside the other applicable steps.

#### Scenario: Active step animation
- **WHEN** the batch is running and the current step is not complete
- **THEN** the active step displays the looping progress animation in the header.

#### Scenario: Failure stops the animation
- **WHEN** the current step fails
- **THEN** the header marks that step as failed and the looping animation stops.

#### Scenario: Reduce Motion is enabled
- **WHEN** a row or step changes stage
- **THEN** text and icons convey the same progress without moving highlights or looping animations.

#### Scenario: Installation succeeds
- **WHEN** APT requests a respring or a userspace reboot
- **THEN** show the matching immediate and deferred actions with logs collapsed. Deferring performs no restart. When no follow-up action is required, offer Done.

#### Scenario: Completion state remains visible
- **WHEN** every operation in the batch has finished
- **THEN** the header remains visible with the Finish step until the user clears or dismisses the queue.

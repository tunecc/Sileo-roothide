# package-detail-size Specification

## Purpose
TBD - created by archiving change show-package-detail-size. Update Purpose after archive.

## Requirements

### Requirement: Display size beneath the author
The package detail header SHALL display the size of the viewed version under the author regardless of installation state.

#### Scenario: Archive size is available
- **WHEN** a package has a known download size or a readable local archive
- **THEN** the header shows the archive size as a quantity and unit without a prefix

#### Scenario: Only local installed metadata exists
- **WHEN** the installed record lacks archive size
- **THEN** use a matching repository build when available, otherwise display the recorded installed footprint as a quantity and unit, or an em dash when neither is known

# package-detail-actions Specification

## Purpose
Give users contextual package operations from the action button wherever it appears on a detail page.

## Requirements

### Requirement: Contextual detail actions
Sileo SHALL expose a grouped native long-press menu on the visible header or navigation action button, preserving its tap behavior and existing transaction eligibility checks.

#### Scenario: Repository package
- **WHEN** the user holds the button for an uninstalled package
- **THEN** applicable version selection, translation, archive download and metadata actions appear, and actions requiring installation are absent.

#### Scenario: Installed package
- **WHEN** the user holds Modify
- **THEN** the menu offers eligible version selection, destructive removal and reinstall actions, using the existing queue operations and available repository versions.

#### Scenario: Block or unblock
- **WHEN** the user chooses Block Updates on an installed package
- **THEN** the user can block permanently or, when a newer candidate exists, through its displayed version. A later update above that version remains eligible. A blocked package offers Unblock.

#### Scenario: Export an archive
- **WHEN** the user chooses Download Package
- **THEN** the archive sharing flow downloads directly for one eligible version, prompts for multiple distinct versions in a repository-grouped sheet, and shares the verified original archive.

#### Scenario: Read metadata
- **WHEN** the user chooses View Package Info in either installation state
- **THEN** a read-only view shows the available control fields of the displayed package in key order.

#### Scenario: Select across enabled repositories
- **WHEN** a reader opens the install or download version picker for an installed or uninstalled package
- **THEN** the sheet groups exact package identifier matches by enabled repository, the current source first. Each source lists its versions in descending Debian order. Selecting a row uses that source and version. The current record has a checkmark, installed versions have a label, and a local record has a notice.

#### Scenario: One downloadable version from several sources
- **WHEN** every eligible source offers the same version
- **THEN** download begins directly, preferring the displayed source when eligible. Installation version selection still allows an explicit choice of source.

# package-contents-tree Specification

## Purpose
Let users inspect the full hierarchy of an installed package and compare file sizes on disk.

## Requirements

### Requirement: Compact installed contents tree
The contents page SHALL initially show every listed path in a compact tree with faint branch connectors, small scalable type and independently collapsible directories.
#### Scenario: Open and navigate
- **WHEN** a user opens package contents or toggles a directory
- **THEN** the full hierarchy starts expanded, toggling affects its descendants, and path copy and file manager actions target the selected entry.

### Requirement: Installed file sizes
The page SHALL show readable on-device logical sizes aligned at the trailing edge of regular-file rows and leave directory sizes blank.
#### Scenario: Inspect files
- **WHEN** a package contains a library, an empty file, a directory or an unavailable path
- **THEN** the library shows its formatted size, the empty file shows 0 B, the directory has no size and the unavailable path shows a dash.

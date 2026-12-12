## ADDED Requirements

### Requirement: Download a package from list long-press menus
Sileo SHALL offer "Download Package" in the long-press context menu for packages shown in list pages (search results, installed, and updates) when the package has at least one downloadable version from an enabled repository, and SHALL run the same verified archive export and share flow as the package detail page.

#### Scenario: Choosing a version starts the export
- **WHEN** the user chooses Download Package from a list context menu and selects a version, or the only downloadable version is used directly
- **THEN** a progress alert appears on the visible list page, the selected version's archive downloads and verifies, and exactly one system share sheet is presented on success

#### Scenario: No downloadable version
- **WHEN** the package has no downloadable archive from any enabled repository
- **THEN** the list context menu omits Download Package

#### Scenario: Failure or cancellation on the list page
- **WHEN** authorization, transfer, or verification fails, or the user cancels the progress alert
- **THEN** no share sheet is presented, the failure reason is shown on the list page when applicable, and the export can be started again

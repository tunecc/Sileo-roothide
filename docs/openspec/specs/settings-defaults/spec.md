# settings-defaults Specification

## Purpose
TBD - created by archiving change default-theme-system. Update Purpose after archive.

## Requirements

### Requirement: Default theme follows the system appearance
When no theme has been selected by the user, Sileo SHALL start with the "System" theme so the app follows the system light or dark appearance.

#### Scenario: First launch with no stored theme
- **WHEN** Sileo starts and no theme name is stored in user defaults
- **THEN** the active theme is "System" and window appearance follows the system setting

#### Scenario: Previously selected theme is preserved
- **WHEN** Sileo starts and a theme name is stored in user defaults
- **THEN** the stored theme is activated instead of the default

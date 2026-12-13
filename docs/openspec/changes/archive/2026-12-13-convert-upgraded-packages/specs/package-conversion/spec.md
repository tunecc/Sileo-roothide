# Spec Delta

## ADDED Requirements

### Requirement: Convert queued upgrades on RootHide
Sileo SHALL offer RootHide conversion for an explicit install of an eligible package queued as an upgrade, using the same eligibility rules and mode choices as a fresh install.

#### Scenario: Upgrade an installed package with a local rootless deb
- **WHEN** the user selects Upgrade for an installed package and the new deb has architecture `iphoneos-arm64` on a RootHide build
- **THEN** the conversion mode choices appear and the converted output enters the install queue instead of the "Not Updated" notice.

#### Scenario: Upgrade from a restricted host
- **WHEN** the explicit upgrade comes from `apt.procurs.us` or `ellekit.space`
- **THEN** no conversion is offered and the existing update notice is shown.

#### Scenario: Fresh install keeps its behavior
- **WHEN** an uninstalled eligible package is queued for install
- **THEN** conversion is offered with the same mode choices as before.

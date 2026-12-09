# Proposal

## Why

Sileo's detail button opens a version picker on long press. Users also need package management, metadata and translation at the point where they read a description.

## What Changes

- Offer a grouped native menu on both detail buttons, with eligible version, removal, reinstall, translation, package info, update blocking and archive actions.
- Nest blocking choices. Group install and archive versions by enabled source in a shared sheet. Reuse the verified archive download and share flow.
- Support original, translated and bilingual descriptions with source and target language controls. Preserve the original Markdown touch surface for third-party long-press actions.

## Capabilities

### New Capabilities

- `package-detail-actions` covers long-press package management and package info.
- `depiction-translation` covers menu-driven page translation through Apple system facilities.

### Modified Capabilities

- `package-archive-sharing` keeps matching builds from different sources visible and downloads directly when only one distinct version is available.

## Impact

Affects the detail buttons, depiction renderer, localization and signed iOS app. Scope is the detail page. List gestures and package solver behavior remain outside the change.

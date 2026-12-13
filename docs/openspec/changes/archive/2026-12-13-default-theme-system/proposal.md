## Why
A fresh Sileo install currently starts on the "Sileo Adaptive" theme. The fork should start on the system appearance so new users see the same light or dark look as iOS without opening Settings first.

## What Changes
- Change the fallback theme used when no theme preference is stored from "Sileo Adaptive" to "System".
- Keep any theme the user has already selected; only the first-run default changes.

## Capabilities
### New Capabilities
- `settings-defaults`: Default appearance values applied when Sileo has no stored user preference.

### Modified Capabilities
- None.

## Impact
`Sileo/UI/Utils/SileoThemeManager.swift` and theme selection tests. No stored preference keys, settings UI, repository data or package-manager behavior change.

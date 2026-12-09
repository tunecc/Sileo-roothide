## Why
Users want to see package size before and after installation without leaving the detail page.

## What Changes
Add a compact third line under the author. Prefer the download archive size, fall back to the installed footprint and display only the formatted quantity and unit. Show an em dash when neither is available.

## Capabilities
### New Capabilities
- `package-detail-size`: Package size in the detail header.

## Impact
Package detail header and localized labels. Use local metadata.

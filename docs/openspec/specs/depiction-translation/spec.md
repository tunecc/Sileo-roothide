# depiction-translation Specification

## Purpose
Let readers understand a package description in their chosen language.

## Requirements

### Requirement: Page translation
Sileo SHALL offer Original, Translated and Compared on supported devices, automatic or explicit source language and a selectable system-supported target defaulting to the user's preferred language. Page translation SHALL use Apple's translation service.

#### Scenario: Choose a reading mode
- **WHEN** the reader selects a language and mode on an installed or uninstalled package page
- **THEN** eligible description text appears in that mode, links keep their destinations, bilingual text pairs originals with translations, and Original restores the source.

#### Scenario: Remember the target across packages
- **WHEN** the reader explicitly chooses a target language
- **THEN** subsequent package pages and later launches use that target. Without an explicit choice, the app follows the system language. Source language remains page-specific.

#### Scenario: See the selected translation languages
- **WHEN** the translation menu opens
- **THEN** Source Language and Target Language display the current localized selection as a subtitle. Source Language shows Detect Language when automatic detection is selected. On expansion, the selected option has a checkmark, including equivalent language identifiers returned by the system.

#### Scenario: Translation unavailable or cancelled
- **WHEN** a language pair is unavailable, a request fails or the reader cancels or leaves
- **THEN** the page retains its last usable state, explicit failure receives feedback, and late responses cannot update another page.

#### Scenario: Device fallback
- **WHEN** the system-preferred translation route fails
- **THEN** the app attempts device-only translation when available and reports failure if neither route succeeds.

### Requirement: Preserve description touch handling
Sileo SHALL render Markdown with its original text view hierarchy and reserve built-in translation for the package action menu.

#### Scenario: Hold a package description
- **WHEN** the reader holds description text
- **THEN** Sileo adds neither a selectable overlay nor a page translation recognizer. Existing link targets and third-party touch handling remain available.

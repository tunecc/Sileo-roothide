## Approach
Use a single explicit default constant, `"System"`, where `SileoThemeManager` currently falls back to `"Sileo Adaptive"`. Theme resolution keeps the existing precedence: a stored theme name wins when it matches a bundled or user theme, otherwise the default is used.

To keep the first-run behavior testable, give `SileoThemeManager` an injectable `UserDefaults` instance that defaults to `.standard`. All theme reads and writes in the manager use that instance, so tests can verify first-run and saved-theme behavior without touching the app's real preferences.

## Trade-offs
- Existing installs keep their stored `currentTheme`; only fresh installs and cleared preferences get the new default. This matches "default configuration" and avoids surprising current users.
- An explicit constant is clearer than deleting the iOS 13 availability branch, and keeps the old behavior only as an unknown-theme fallback.

## Risks
- If "System" is missing from the theme list, resolution must not crash. The existing `?? 0` fallback to the first theme is retained.
- Injecting `UserDefaults` changes initializer signatures used by the app; the default argument keeps call sites unchanged.

## Testing
Add backend tests that create an isolated `UserDefaults` suite: no stored theme resolves to "System", and a stored theme name resolves to that theme. Run the Sileo Backend Tests suite, build the RootHide package, and install it on the test iPhone to confirm the packaged version.

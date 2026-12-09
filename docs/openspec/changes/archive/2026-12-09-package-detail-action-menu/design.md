---
comet_change: package-detail-action-menu
role: technical-design
canonical_spec: openspec
archived-with: 2026-12-09-package-detail-action-menu
status: final
---

# Design

## Context

Sileo targets iOS 15 and already resolves queue transactions, update block rules and archive versions. Irisin's PackageMenu builds native inline sections. Its SystemTranslator uses Apple's translation service, with supported pairs reported by the device. MarkdownTextView returns the system selection menu.

## Goals / Non-Goals

Keep translation in the detail action menus and preserve the original description touch surface. List menus, third-party translation services and changes to package transactions are outside scope.

## Decisions

- Build the detail menu from the current package and installation, queue, purchase and repository state at presentation. Group install management, reading and update/archive actions. Revalidate the selected package before dispatch. Retain the normal tap target.
- Call the existing update rule manager and archive sharing flow. Build the metadata reader from the displayed package's original fields.
- Adapt the Apple translation route for the supported OS range. Detect availability, enumerate supported pairs, prefer the system route, then retry using a device model. Verify the packaged app's signing and service access on hardware. Retain MIT attribution for reused Irisin code.
- Keep source depiction data separate from rendered translations. Translate human-readable text and preserve URLs, identifiers, actions and media. Bind progress, cancellation and results to the page and language selection. Restore the previous successful mode on failure.
- Render descriptions through the original CSTextView and CSTextRenderView. Verify link interaction and HammerIt compatibility independently of menu translation.

## Risks / Trade-offs

The private translation service and language coverage vary with OS, signing and installed models. A successful build alone cannot establish availability. Test an online pair, offline behavior and a missing pair on a signed device. Inspect native, Markdown and web-backed descriptions individually.

## Rendering and package signing

Both detail buttons receive a menu provider from PackageViewController. Rebuild eligible actions when the menu opens. A selected action rechecks its package and presents from the button the user held.

Retain the original local or native depiction and its revision. Reuse successful translations for matching original text, package version and language pair in memory. Switching reading mode can render those results immediately. A later depiction supersedes earlier requests. On cancellation restore both the displayed text and the selected menu state.

The app signing input is Sileo/Entitlements.entitlements. Scope the translation entitlement to Sileo. Inspect the built app signature and exercise menu translation and third-party gestures on hardware. Verify link targets, archive version selection, queued-package behavior and late or cancelled translation results.

The version sheet groups eligible matching identifiers by repository and deduplicates versions within each group using the package architecture preference. Show the current source first and sort each group using Debian version order. Treat an archive selection as a concrete repository build throughout authorization, download and sharing. A single distinct version downloads immediately.

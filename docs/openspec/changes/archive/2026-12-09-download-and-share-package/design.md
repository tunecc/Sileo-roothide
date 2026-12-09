---
comet_change: download-and-share-package
role: technical-design
canonical_spec: openspec
archived-with: 2026-12-09-download-and-share-package
status: final
---

# Download and share a package

The [acceptance scenarios](specs/package-archive-sharing/spec.md) define the behavior. Both detail-page buttons export the original repository archive for the chosen version.

## Detail-page action

PackageViewController configures the header and navigation PackageQueueButton instances with the same export action. Add “Download Package” / “下载安装包” to the existing version sheet when a long press begins on an eligible package, including Modify on installed detail pages. For installed entries, collect downloadable versions from enabled sources. Deduplicate identical versions, preferring the displayed source, and sort newest first using Debian version ordering. A single version starts immediately. Multiple versions open a dedicated download picker. Programmatic version selection, existing version actions, ordinary taps and buttons outside the detail page keep their current behavior.

## Transfer and authorization

Capture the selected package, source, version and architecture when the action starts. Use the existing repository URL resolution and download provider with progress and cancellation. For commercial packages, check availability and purchase status and require the authorized download URL. Treat a denial as terminal. Validate the completed file with DownloadManager’s repository hash check before presenting it. The share path does not modify the install queue or invoke RootHide conversion.

## Presentation and lifetime

Store the verified bytes in a per-request temporary directory. Form a safe, readable .deb filename from the package identifier, version and architecture. Pass its local file URL to UIActivityViewController. Dismiss progress before presenting from the visible detail page and anchor iPad presentation to the visible button. Keep the file alive until the share controller finishes or is dismissed.

Cancellation applies while resolving authorization, transferring bytes and checking the file. A cancelled request, a page that is no longer visible, or duplicate callbacks cannot present a share sheet. Clean up owned files on failure, cancellation and share completion. Present actionable errors on the active page and allow retry.

## Verification

Exercise both detail buttons, one and multiple available versions, installed and uninstalled packages, purchase denial, network and hash failures, cancellation during authorization and transfer, and iPad presentation. Check the file URL, extension and byte identity for ordinary and convertible packages. Verify that “Save to Files” yields a readable original archive and that the install queue stays unchanged.

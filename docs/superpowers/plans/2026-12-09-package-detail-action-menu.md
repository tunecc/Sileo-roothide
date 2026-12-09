---
change: package-detail-action-menu
design-doc: docs/openspec/changes/package-detail-action-menu/design.md
base-ref: eb9ba6cda133b4e11a546439823078a73ce7030b
archived-with: 2026-12-09-package-detail-action-menu
---
# Detail menu implementation plan

<!-- comet-task-authority: docs/openspec/changes/package-detail-action-menu/tasks.md -->

Start with failing behavior checks. Reuse the archive picker and queue checks. Adapt the MIT-licensed translation adapter and keep a page-scoped render snapshot. Build with the packaging Makefile and inspect its entitlement before hardware verification.

1. 1.1 Wire both detail buttons to the grouped long-press menu and exercise short-tap and queue eligibility. <!-- comet-task-ref:64f3c650-44ca-4e94-b595-f6ef9dccb1bb -->
2. 1.2 Connect install version, removal, reinstall, update rule choices and metadata to the displayed package. <!-- comet-task-ref:301cfb2a-e161-4c31-9c7c-e9311fa19aa7 -->
3. 1.3 Verify zero, single and multiple eligible download versions and system sharing. <!-- comet-task-ref:acca9554-d2da-423d-aefe-eb24e995c171 -->
4. 2.1 Integrate the Apple translation service, language discovery, signing and model fallback, retaining applicable license notices. <!-- comet-task-ref:e1c68158-b418-4f41-b55b-618bd6cb7a8e -->
5. 2.2 Render original, translated and paired text with source and target selection, cancellation and stale response protection. <!-- comet-task-ref:a0c94793-f527-43ec-8ab0-92a83e1d074e -->
6. 2.3 Enable selected-passage translation from description text and check links and selection on supported depiction types. <!-- comet-task-ref:ec920af0-f276-4d0c-87e7-d428eac2db15 -->
7. 3.1 Build the signed iOS package and verify both action button locations for installed and uninstalled packages. <!-- comet-task-ref:9ac1a272-864b-443e-b100-a9d9888ed7af -->
8. 3.2 Verify whole-page and selected-text translation on device, including unsupported pairs, offline fallback and returning to Original. <!-- comet-task-ref:4a13a0c4-f6c1-42c5-9e23-adc5ec4e6eb5 -->

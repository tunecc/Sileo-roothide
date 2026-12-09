# UIKit queue design candidate

Status: candidate for Design approval. The user approved the mixed-queue preview and entry into UIKit design. Implementation and device verification follow in Build and Verify.

## Ownership and entry points

Keep the existing DownloadsTableViewController, XIB footer, DownloadsTableViewCell and popup as the installation surface. PackageQueueButton and the list action already converge on DownloadManager.add. Replace the explicit eligible-install branch that currently invokes beginConversion with insertion of a pending conversion request. Route lookup, removal, clear, bulk counts and popup badges through the same model. Keep the existing preference, eligibility and mode checks; recheck the dynamic patch match at execution. Bind a local import to a readable owned input before its provider can release it. Defer hashing, conversion and all remote downloads until confirmation. Retain the existing source and package verification code. Ordinary-only queues continue through the existing APT preparation path.

## One confirmed batch

DownloadManager owns a batch identifier, queue revision and each item's attempt identifier. Key a selection by identifier, version, architecture and repository identity or private local import identity. Dedupe identical taps; replacing a conflicting selection invalidates the old attempt. Publish immutable snapshots to the main thread. Perform network and conversion work outside the UI and APT queues; deliver state changes through a single serial owner. Check attempt and batch identity at every completion, including cleanup. The viewer can dismiss and reopen without cancelling.

On Confirm, freeze the visible selection and approved APT operations. Fetch remote inputs with the current downloader, retain hash-verified sources in private job directories and process conversions serially. Show local jobs waiting for conversion immediately; report byte fractions only with a known total. Each ready job owns a validated artifact and its digest. Retry reuses only still-valid input or output from the matching job. Remove and clear release files after active workers finish. Never use a package-name-only cached output to satisfy another source or version.

Dependency resolution happens against the converted package metadata. The existing reloadData(recheckPackages:) asserts that the queue is idle, so factor the resolution operation out of that UI/idle entry point and invoke it on aptQueue during preparation. If resolution changes user-visible operations, show the revised plan, including removals and essential-package warnings, and await confirmation. Fetch and validate newly approved dependencies before install. Keep one exclusive transition to installing. DownloadsTableViewController.checkReady, progress callbacks and foreground notifications all consult that transition before transferToAction/startAction can reach APTWrapper.performOperations. A failed or unconfirmed plan cannot cross it. Preserve the existing APT interaction path for prompts that genuinely require an answer.

## UIKit presentation and animation

Render a self-sizing batch header within the native queue sheet. Keep the package image and name anchored in each row. A fixed trailing status position prevents the list from jumping when a download changes to conversion. At accessibility text sizes allow the status to wrap below the name. Stage changes update the visible header and affected rows; do not reload and animate the entire table for every network callback. Reused cells reset progress, status icon, color and animations from the latest snapshot.

Use the Sileo tint for the current stage, a checkmark for ready and a brief error message with Retry for failure. The header displays the active phase and an explicit unit, such as “Converting · package 1 of 2”. Use a slim segmented phase indicator. Crossfade the status label and checkmark for about 180 ms; use a restrained opacity pulse only on the active conversion segment. Pause motion offscreen. Under Reduce Motion render immediate changes and static symbols. Use existing theme colors and supported UIKit APIs, an accessible combined row label, and VoiceOver announcements for phase changes, errors and completion. Do not announce each byte update. Support light/dark appearance, localized long names and Dynamic Type.

## Logs and completion

Keep per-attempt errors and the full transaction diagnostic output available from Details. Display actionable localized messages inline, including HTTP 404. Offer Copy Full Log on failure and record prior attempts in the batch history. Distinguish diagnostic stderr from the actual result when choosing success or failure. Completion replaces the progress header and rows with the actual finish controls. Reuse updateCompleteButton and the existing finish dispatcher; the visible label must accurately identify respring, userspace reboot, relaunch, cache refresh or Done. Later dismisses the finished queue without executing a finish command. Preserve any pending maintenance flags.

AlwaysShowLog defaults to false. Honor an explicit enabled value, including during a mixed transaction; otherwise keep the detailed log closed even on error and offer Details and Copy Full Log. Preserve existing saved preferences. For conversion batches always wait for explicit user input before executing a finish action, including when AutoComplete is enabled.

## Verification and tradeoffs

Keeping the existing sheet preserves the native install confirmation and one APT transaction. Driving separate per-package status cards would split cancellation and finish ownership. Serial conversion bounds temporary disk use and file contention; existing downloader concurrency can still serve independent inputs. No new background persistence, helper dependency or patch format is proposed. No Spec Patch is required.

Use fake downloads, converters and an install spy to cover cancellation during hashing/conversion, late callbacks, 404 retry with a ready sibling, duplicate confirmation, changed dependencies and a second confirmation. Verify identity collisions, local input lifetime and release after install. Exercise mixed and ordinary batches on device. Check stage layout, cell reuse, Dynamic Type, VoiceOver, Reduce Motion and both appearance modes. Verify finish-action routing with test doubles so immediate reboot/respring paths can be checked without restarting the device. Device tests should record which paths actually ran.

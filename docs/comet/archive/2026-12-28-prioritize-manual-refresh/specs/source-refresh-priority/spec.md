# source-refresh-priority

## Purpose

Define how Sileo prioritizes explicitly requested software-source refreshes—manual refresh of a single source, automatic refresh after adding or importing sources, and refreshing explicitly selected sources from settings—while a refresh round is already running. This capability covers priority scheduling inside the single active refresh round, promotion of already-pending sources, in-flight reuse, immediate start when normal capacity is full, and lossless handoff across round finalization.

Concurrency limits, per-host fairness, connection reuse, stall/kill windows, failure classification, auto-disable policy, refresh entry points, settings UI, and persisted refresh state keep their existing semantics and MUST NOT change because of this capability.

## Requirements

### Requirement: Explicit source refresh requests are never dropped while a round is running

A refresh request that explicitly names one or more sources (selection mode `.explicit`) MUST NOT be ignored because another refresh round is active. The requested sources MUST be scheduled in the active round as priority jobs.

For example, manually refreshing one source from the swipe action or context menu while a background or full refresh round is running starts that source's refresh in the active round instead of returning immediately with no work performed.

### Requirement: Priority jobs run ahead of all normal pending sources

Priority jobs MUST be executed before every non-priority pending source of the active round, regardless of the normal source ordering. When a requested source is already waiting in the active round's pending queue, its existing job MUST be promoted ahead of all normal pending sources instead of adding a duplicate job.

For example, a source that was waiting in the middle of a 200-source round is moved to the front when the user refreshes it manually, and starts before any other waiting source.

### Requirement: In-flight priority targets are not refreshed twice

When a requested source is already in flight in the active round, the request MUST NOT start a second concurrent refresh of that source. The request MUST be satisfied by the existing in-flight attempt and its completion callback MUST be invoked exactly once, when that attempt finishes. Results and refresh state for that source MUST be recorded once.

### Requirement: Priority jobs start immediately even when normal capacity is full

A priority job MUST NOT wait for a normal concurrency slot or per-host slot. When the active round has reached its base concurrency limit, adaptive limit, or per-host limit, an explicitly requested source MUST still start immediately as an additional in-flight job. Normal pending sources MUST continue to obey the round's concurrency and per-host limits, and the stall, kill, and total windows MUST remain unchanged.

For example, with six normal sources in flight at the Wi-Fi base limit, a manual single-source refresh starts immediately alongside them. A priority job that is killed for stalling releases its capacity the same way as a normal job.

### Requirement: Explicit requests are not lost across round finalization

An explicit source refresh request that arrives after the active round has finished its work but before its round gate is released MUST NOT be dropped. It MUST either attach to the still-active round or start immediately after the active round finishes. Every explicit request MUST receive exactly one completion callback.

### Requirement: Existing round exclusivity and ordinary refresh semantics are preserved

While a refresh round is active, requesting a full, active-all, or background refresh MUST NOT start an overlapping second round; that behavior stays unchanged. A single refresh round remains the only active round. Explicit priority refreshes MUST preserve the request's `force`, `forceReload`, and selection mode semantics, including success/failure recording, error reporting, and auto-enable behavior for auto-disabled sources.

For example, adding a source still forces a fresh fetch with reload, and refreshing a disabled source from settings still re-enables it only after a successful refresh.

## Acceptance Mapping

- A1: Explicit single-source manual refresh during an active round runs ahead of all normal pending sources and is not dropped.
- A2: Newly added/imported sources are refreshed with priority during an active round.
- A3: Pending priority targets are promoted; in-flight targets are reused without a duplicate request and recorded once.
- A4: Priority jobs start immediately when normal concurrency or per-host capacity is full; normal jobs keep existing limits and windows.
- A5: Explicit requests during round finalization are not lost and complete exactly once.
- A6: Full/background refresh round exclusivity and ordinary refresh order remain unchanged.
- A7: Unit tests, full backend test suite, and simulator build pass.
- A8: Bilingual Unreleased changelog entry passes `changelog.py --check`.
- A9: iPhone test package builds, installs, and reports the expected version; manual on-device verification passes.

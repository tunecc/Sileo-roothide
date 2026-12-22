# source-refresh-concurrency

## Purpose

Define how Sileo's software-source refresh round decides how many sources run at once, how sources on the same host share capacity, and how downloads reuse HTTP connections. This capability covers refresh concurrency, per-host fairness, and the refresh HTTP transport.

Index selection, Release/index validation, decompression and compilation, failure classification, auto-disable and recovery, reporting, refresh entry points, settings UI, and persisted refresh state are existing refresh semantics. They are outside this capability and MUST NOT change because of it.

## Requirements

### Requirement: Foreground automatic concurrency follows the active network type

When Source Refresh Concurrency is Auto (setting value 0), a foreground refresh round MUST use a base limit of 6 on Wi-Fi or wired Ethernet, 4 on cellular, and 4 on any other or unknown network. The base limit MUST NOT exceed the number of sources in the round. The network type MUST be sampled once when the round starts and MUST NOT change the limit while the round is running.

For example, a 227-source round on Wi-Fi uses 6; the same round on cellular uses 4; a 2-source round uses 2; an unknown network uses 4.

### Requirement: Background and manual override limits stay bounded

A background round MUST use a base concurrency of 2 when Auto is selected, and a hard maximum of 4. A manual Source Refresh Concurrency value greater than 0 MUST override the foreground base limit; it MUST NOT raise a background round above 4. The foreground hard maximum MUST be 12 for Auto, and `max(12, override)` when a manual value is set.

For example, a background round with a manual value of 20 still uses a base of 4 and a hard maximum of 4. A foreground manual value of 8 uses a base of 8 and a hard maximum of 12; a foreground manual value of 20 uses a base of 20 and a hard maximum of 20.

### Requirement: Stall give-away and cancellation windows are preserved

The scheduler MUST keep `stall = 8s`. It MUST allow a stalled source to yield its slot, raising the limit by one per stalled source up to the hard maximum; when every remaining in-flight source is stalled, it MUST hold the limit at the base instead of adding slots. A source MUST be killed when it has been idle for at least `kill` seconds, or when it has been idle for at least `stall` seconds and its age is at least `total`. `kill` MUST be `max(25s, configured request timeout)` and `total` MUST be `max(90s, 3 × configured request timeout)`. A request still inside its configured per-request timeout MUST NOT be killed early by the scheduler.

For example, 4 active sources plus 20 stalled sources raise the limit to 12 (the foreground hard maximum) without killing the stalled sources yet. When all in-flight sources are stalled, the limit stays at the base. A stalled source is killed at the kill window, and a slow but steadily progressing download is allowed to finish.

### Requirement: At most three sources per host run at once

Within one refresh round, at most 3 sources whose URLs share the same host and effective port MUST be in flight at the same time. The host key MUST use the lowercased host; the port MUST be included only when it is not the scheme's default (HTTP 80, HTTPS 443). A URL without a host MUST NOT be limited by this rule. When the next pending source's host is saturated, the coordinator MUST skip that source for the moment and consider later pending sources on other hosts. A host slot MUST be released when the source finishes or is killed; a killed source's later completion callback MUST NOT release the slot a second time. The round-wide unreachable-host skip MUST take precedence over the host limit, and skipped sources MUST NOT occupy a host slot. Parallel requests inside one source (for example Release and the preferred index) remain allowed.

For example, 5 pending sources on one host run at most 3 at a time; the other 2 wait for a slot. If the next pending source is saturated but a later source uses another host, the other host starts first. `https://repo.example/` and `https://repo.example:443/` share a key, while `https://repo.example:8443/` does not. A source skipped because its host was unreachable earlier in the round does not consume a slot. Killing one of three in-flight sources releases its slot immediately.

### Requirement: Downloads reuse URLSession connections

All downloads inside one refresh round MUST reuse a shared `URLSession` instead of creating and invalidating a session per request. Sessions MUST be pooled by the request timeout value: requests with the same timeout MUST share one session instance, and requests with a different timeout MUST use a different session. Pooled sessions MUST remain alive for later rounds and MUST NOT be invalidated when an individual download completes. Each pooled session MUST set `httpMaximumConnectionsPerHost` to 3 and MUST NOT use a `URLCache`. The transport MUST preserve each request's configured `timeoutInterval`, response status classification, temporary-file handling, and result reporting.

For example, two downloads with a 20-second timeout use the same session; a 5-second download uses a different session whose `timeoutIntervalForRequest` is 5 seconds. Each pooled session reports `httpMaximumConnectionsPerHost == 3` and a nil `urlCache`. Completing, failing, or cancelling one download does not invalidate the pool.

### Requirement: Download activity, progress, and cancellation are preserved

The refresh transport MUST continue to report activity when a response arrives, when body data arrives, and through the existing per-source CPU heartbeat. It MUST continue to write response bodies to a unique temporary file, report download progress, return `completed` with the status and file for 200/206/304, return `failed` for other statuses or transport errors, and return `cancelled` when the source is cancelled. Cancelling a source MUST cancel its active tasks and remove temporary files. A slow but steadily progressing download MUST be allowed to finish.

For example, a response or body chunk refreshes the source's activity timestamp, so moving data is not treated as stalled. A download that stops making progress past the kill window is cancelled, reported as a timeout, and leaves the previous cache and report intact. A slow steady download completes and writes its full body to the temporary file. A cancelled source's active tasks and temporary files are cleaned up.

### Requirement: User-visible refresh semantics are unchanged

This capability MUST NOT change refresh entry points or selection modes, auto-disable or manual-disable protection, failure categories or reports, the Source Refresh Timeout and Concurrency setting keys, the `repo-refresh-state.json` format, background refresh triggering, or localization. The only user-visible changes are faster connection reuse and the foreground Auto default values described above.

For example, refreshing active sources, refreshing all sources, and a background refresh select the same sources as before, and only one round runs at a time. 404/410, 401/403/451, 429, 5xx, network errors, and damaged content are classified and counted exactly as before; manual disables remain protected. The persisted refresh state keeps its schema and fields.

## Acceptance Mapping

- A1: Network-aware foreground defaults, background and manual limits, and unchanged stall/kill/total windows.
- A2: Shared, timeout-keyed URLSession pool with 3 connections per host and no URLCache.
- A3: Three-source per-host limit with correct release, skip, and unreachable-host precedence.
- A4: Preserved activity, progress, cancellation, and slow-download behavior.
- A5: Unchanged user-visible refresh semantics.
- A6: Bilingual Unreleased changelog entry and passing `changelog.py --check`.
- A7: Simulator build and full backend test suite pass.
- A8: iPhone test package builds, installs, and reports the expected version.

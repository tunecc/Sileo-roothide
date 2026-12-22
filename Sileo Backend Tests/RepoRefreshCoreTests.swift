//
//  RepoRefreshCoreTests.swift
//  Sileo Backend Tests
//

import XCTest
@testable import Sileo

final class RepoRefreshCoreTests: XCTestCase {
    private func url(_ string: String) -> URL {
        URL(string: string)!
    }

    // MARK: - Concurrency defaults (A1)

    func testDefaultConcurrencyFollowsNetworkKind() {
        let wifi = RepoRefreshConcurrency.limits(isBackground: false, override: 0, network: .wifi, timeoutSeconds: 20, repoCount: 227)
        XCTAssertEqual(wifi.base, 6)
        XCTAssertEqual(wifi.hardMax, 12)
        XCTAssertEqual(wifi.stall, 8)
        XCTAssertEqual(wifi.kill, 25)
        XCTAssertEqual(wifi.total, 90)
        XCTAssertEqual(wifi.hostLimit, 3)

        let cellular = RepoRefreshConcurrency.limits(isBackground: false, override: 0, network: .cellular, timeoutSeconds: 20, repoCount: 227)
        XCTAssertEqual(cellular.base, 4)
        XCTAssertEqual(cellular.hardMax, 12)

        let other = RepoRefreshConcurrency.limits(isBackground: false, override: 0, network: .other, timeoutSeconds: 20, repoCount: 227)
        XCTAssertEqual(other.base, 4)
        XCTAssertEqual(other.hardMax, 12)

        // Never more sources than there are to refresh.
        let small = RepoRefreshConcurrency.limits(isBackground: false, override: 0, network: .wifi, timeoutSeconds: 20, repoCount: 2)
        XCTAssertEqual(small.base, 2)
        XCTAssertEqual(small.hardMax, 12)
    }

    func testConcurrencyOverrideAndBackgroundCeiling() {
        let override = RepoRefreshConcurrency.limits(isBackground: false, override: 8, network: .wifi, timeoutSeconds: 20, repoCount: 100)
        XCTAssertEqual(override.base, 8)
        XCTAssertEqual(override.hardMax, 12)

        let highOverride = RepoRefreshConcurrency.limits(isBackground: false, override: 20, network: .wifi, timeoutSeconds: 20, repoCount: 100)
        XCTAssertEqual(highOverride.base, 20)
        XCTAssertEqual(highOverride.hardMax, 20)

        let backgroundAuto = RepoRefreshConcurrency.limits(isBackground: true, override: 0, network: .wifi, timeoutSeconds: 20, repoCount: 100)
        XCTAssertEqual(backgroundAuto.base, 2)
        XCTAssertEqual(backgroundAuto.hardMax, 4)

        let backgroundOverride = RepoRefreshConcurrency.limits(isBackground: true, override: 20, network: .wifi, timeoutSeconds: 20, repoCount: 100)
        XCTAssertEqual(backgroundOverride.base, 4)
        XCTAssertEqual(backgroundOverride.hardMax, 4)
    }

    func testHostKeyNormalization() {
        XCTAssertEqual(RepoHostKey.key(for: url("https://Repo.Example/")), "repo.example")
        XCTAssertEqual(RepoHostKey.key(for: url("https://repo.example:443/")), "repo.example")
        XCTAssertEqual(RepoHostKey.key(for: url("http://repo.example:80/")), "repo.example")
        XCTAssertEqual(RepoHostKey.key(for: url("https://repo.example:8443/")), "repo.example:8443")
        XCTAssertEqual(RepoHostKey.key(for: url("http://repo.example:8080/")), "repo.example:8080")
        XCTAssertNil(RepoHostKey.key(for: url("file:///tmp/repo/")))
    }

    func testHostFlightGateLimitsAndReleases() {
        let gate = RepoHostFlightGate(limit: 3)
        XCTAssertTrue(gate.canStart(nil))
        gate.start(nil)
        gate.finish(nil)

        XCTAssertTrue(gate.canStart("repo.example"))
        gate.start("repo.example")
        gate.start("repo.example")
        gate.start("repo.example")
        XCTAssertFalse(gate.canStart("repo.example"))
        XCTAssertTrue(gate.canStart("other.example"))
        gate.finish("repo.example")
        XCTAssertTrue(gate.canStart("repo.example"))
    }

    func testAdaptiveLimitCapsAtTwelveWhenStalledSourcesYieldSlots() {
        let now = Date(timeIntervalSince1970: 3000)
        let limits = RepoRefreshConcurrency.limits(isBackground: false, override: 0, network: .wifi, timeoutSeconds: 20, repoCount: 100)
        let fresh = (0..<4).map { index in
            RepoRefreshScheduler.Flight(
                url: url("https://fresh\(index).example/"),
                started: now.addingTimeInterval(-1),
                lastActivity: now
            )
        }
        let stalled = (0..<20).map { index in
            RepoRefreshScheduler.Flight(
                url: url("https://stalled\(index).example/"),
                started: now.addingTimeInterval(-10),
                lastActivity: now.addingTimeInterval(-9)
            )
        }
        let decision = RepoRefreshScheduler.decide(inFlight: fresh + stalled, now: now, limits: limits)
        XCTAssertEqual(decision.stalled.count, 20)
        XCTAssertTrue(decision.kill.isEmpty)
        XCTAssertEqual(decision.limit, 12)
        XCTAssertEqual(decision.slots, 0)
    }

    // MARK: - Scheduler

    func testSchedulerStallKillAndHeldBack() {
        let now = Date(timeIntervalSince1970: 1000)
        let limits = RepoRefreshScheduler.Limits(stall: 8, kill: 25, total: 90, base: 2, hardMax: 4)
        let fresh = RepoRefreshScheduler.Flight(url: url("https://a.example/"), started: now.addingTimeInterval(-2), lastActivity: now)
        let stalled = RepoRefreshScheduler.Flight(url: url("https://b.example/"), started: now.addingTimeInterval(-10), lastActivity: now.addingTimeInterval(-9))
        let decision = RepoRefreshScheduler.decide(inFlight: [fresh, stalled], now: now, limits: limits)
        XCTAssertEqual(decision.stalled, [url("https://b.example/")])
        XCTAssertTrue(decision.kill.isEmpty)
        XCTAssertEqual(decision.limit, 3)
        XCTAssertEqual(decision.slots, 1)
        XCTAssertFalse(decision.heldBack)

        let allStalled = RepoRefreshScheduler.decide(inFlight: [fresh, stalled], now: now.addingTimeInterval(15), limits: limits)
        XCTAssertTrue(allStalled.heldBack)
        XCTAssertEqual(allStalled.limit, 2)
        XCTAssertEqual(allStalled.slots, 0)
        XCTAssertTrue(allStalled.kill.isEmpty)

        let killed = RepoRefreshScheduler.decide(inFlight: [fresh, stalled], now: now.addingTimeInterval(16), limits: limits)
        XCTAssertTrue(killed.kill.contains(url("https://b.example/")))
        XCTAssertFalse(killed.kill.contains(url("https://a.example/")))
    }

    func testSchedulerTotalOnlyAppliesToStalledFlights() {
        let now = Date(timeIntervalSince1970: 2000)
        let limits = RepoRefreshScheduler.Limits(stall: 8, kill: 25, total: 30, base: 1, hardMax: 2)
        let activeLong = RepoRefreshScheduler.Flight(
            url: url("https://slow.example/"),
            started: now.addingTimeInterval(-120),
            lastActivity: now.addingTimeInterval(-1)
        )
        let decision = RepoRefreshScheduler.decide(inFlight: [activeLong], now: now, limits: limits)
        XCTAssertTrue(decision.kill.isEmpty)

        let quietLong = RepoRefreshScheduler.Flight(
            url: url("https://quiet.example/"),
            started: now.addingTimeInterval(-120),
            lastActivity: now.addingTimeInterval(-9)
        )
        let quietDecision = RepoRefreshScheduler.decide(inFlight: [quietLong], now: now, limits: limits)
        XCTAssertEqual(quietDecision.kill, [url("https://quiet.example/")])
    }

    func testSchedulerOrderRanksHealthyFastThenUnknownThenFailed() {
        let fast = url("https://fast.example/")
        let slow = url("https://slow.example/")
        let unknown = url("https://new.example/")
        let failed = url("https://dead.example/")
        let reports: [URL: RepoRefreshReport] = [
            fast: RepoRefreshReport(duration: 1, succeeded: true),
            slow: RepoRefreshReport(duration: 5, succeeded: true),
            failed: RepoRefreshReport(duration: 2, succeeded: false, category: .network, issues: [RepoRefreshIssue(code: .unreachable)])
        ]
        let ordered = RepoRefreshScheduler.order([failed, unknown, slow, fast], reports: reports)
        XCTAssertEqual(ordered, [fast, slow, unknown, failed])
        XCTAssertTrue(reports[failed]!.failedToFetch)
    }

    func testSchedulerDoesNotKillConnectPhaseInsideTimeoutCap() {
        let now = Date(timeIntervalSince1970: 4000)
        let target = url("https://slow-connect.example/")
        for timeout in [1.0, 10.0, 20.0, 25.0, 30.0, 60.0, 120.0] {
            let limits = RepoRefreshConcurrency.limits(
                isBackground: false,
                override: 0,
                network: .wifi,
                timeoutSeconds: timeout,
                repoCount: 10
            )
            XCTAssertGreaterThanOrEqual(limits.kill, timeout, "kill window must not undercut the timeout cap \(timeout)")
        }

        let defaults = RepoRefreshConcurrency.limits(isBackground: false, override: 0, network: .wifi, timeoutSeconds: 20, repoCount: 10)
        // A request still waiting for headers inside the timeout window is
        // stalled (it gives away its slot) but is not cancelled.
        let waiting = RepoRefreshScheduler.Flight(
            url: target,
            started: now.addingTimeInterval(-19.5),
            lastActivity: now.addingTimeInterval(-19.5)
        )
        let waitingDecision = RepoRefreshScheduler.decide(inFlight: [waiting], now: now, limits: defaults)
        XCTAssertTrue(waitingDecision.stalled.contains(target))
        XCTAssertTrue(waitingDecision.kill.isEmpty)

        // Only after the kill window may the scheduler cancel it.
        let expired = RepoRefreshScheduler.Flight(
            url: target,
            started: now.addingTimeInterval(-25.1),
            lastActivity: now.addingTimeInterval(-25.1)
        )
        let expiredDecision = RepoRefreshScheduler.decide(inFlight: [expired], now: now, limits: defaults)
        XCTAssertEqual(expiredDecision.kill, [target])
    }

    // MARK: - Round congestion (A3)

    func testCongestedRoundTimeoutDoesNotCountOrAutoDisable() {
        let settings = RepoRefreshCounterSettings(
            timeoutAutoDisableEnabled: true,
            timeoutThreshold: 1,
            httpErrorAutoDisableEnabled: true,
            httpErrorThreshold: 1,
            http522Treatment: .timeout
        )
        let counters = RepoRefreshCounters(consecutiveTimeoutCount: 0)
        let congested = RepoRefreshStatePolicy.applyFailure(
            category: .timeout,
            statusCode: nil,
            counters: counters,
            settings: settings,
            roundCongested: true
        )
        XCTAssertNil(congested.autoDisableReason)
        XCTAssertEqual(congested.counters, counters)
        XCTAssertTrue(congested.didRecordFailure)

        // Same timeout in a healthy round still counts toward the user's
        // threshold.
        let healthyRound = RepoRefreshStatePolicy.applyFailure(
            category: .timeout,
            statusCode: nil,
            counters: counters,
            settings: settings,
            roundCongested: false
        )
        XCTAssertEqual(healthyRound.autoDisableReason, .autoTimeout)
        XCTAssertEqual(healthyRound.counters.consecutiveTimeoutCount, 1)
    }

    func testRoundSummaryCongestionRequiresMajorityTimeouts() {
        XCTAssertTrue(RepoRefreshRoundPolicy.isCongested(RepoRefreshRoundSummary(completed: 5, succeeded: 1, timedOut: 4)))
        XCTAssertTrue(RepoRefreshRoundPolicy.isCongested(RepoRefreshRoundSummary(completed: 3, succeeded: 1, timedOut: 2)))
        XCTAssertFalse(RepoRefreshRoundPolicy.isCongested(RepoRefreshRoundSummary(completed: 5, succeeded: 4, timedOut: 1)))
        XCTAssertFalse(RepoRefreshRoundPolicy.isCongested(RepoRefreshRoundSummary(completed: 4, succeeded: 2, timedOut: 2)))
        XCTAssertFalse(RepoRefreshRoundPolicy.isCongested(RepoRefreshRoundSummary(completed: 1, succeeded: 0, timedOut: 1)))

        var summary = RepoRefreshRoundSummary()
        summary.record(RepoRefreshReport(duration: 1, succeeded: true))
        summary.record(RepoRefreshReport(duration: 1, succeeded: false, category: .timeout))
        summary.record(RepoRefreshReport(duration: 1, succeeded: false, category: .network))
        XCTAssertEqual(summary, RepoRefreshRoundSummary(completed: 3, succeeded: 1, timedOut: 1))
    }

    // MARK: - Round gate (A4)

    func testRoundGateAllowsOnlyOneActiveRound() {
        let gate = RepoRefreshRoundGate()
        XCTAssertFalse(gate.isRunning)
        XCTAssertTrue(gate.tryBegin())
        XCTAssertTrue(gate.isRunning)
        XCTAssertFalse(gate.tryBegin())
        gate.end()
        XCTAssertFalse(gate.isRunning)
        XCTAssertTrue(gate.tryBegin())
        gate.end()
    }

    @MainActor
    func testRepoManagerRejectsOverlappingRefreshRound() {
        let manager = RepoManager()
        XCTAssertTrue(manager.refreshRoundGate.tryBegin())
        defer { manager.refreshRoundGate.end() }
        let rejected = expectation(description: "overlapping refresh is rejected")
        manager.update(force: false, forceReload: false, isBackground: false, selectionMode: .activeOnly, repos: []) { didFindErrors, output in
            XCTAssertFalse(didFindErrors)
            XCTAssertEqual(output.length, 0)
            rejected.fulfill()
        }
        wait(for: [rejected], timeout: 3)
    }

    // MARK: - Download result classification

    func testDownloadClassificationSeparatesReal522FromConnectionFailures() {
        XCTAssertEqual(RepoDownloadClassifier.classify(status: 522, error: nil), .serverError(522))
        XCTAssertEqual(RepoDownloadClassifier.classify(status: 200, error: nil), .data)
        XCTAssertEqual(RepoDownloadClassifier.classify(status: 206, error: nil), .data)
        XCTAssertEqual(RepoDownloadClassifier.classify(status: 304, error: nil), .notModified)
        XCTAssertEqual(RepoDownloadClassifier.classify(status: 404, error: nil), .absent(404))
        XCTAssertEqual(RepoDownloadClassifier.classify(status: 410, error: nil), .absent(410))
        XCTAssertEqual(RepoDownloadClassifier.classify(status: 429, error: nil), .absent(429))
        XCTAssertEqual(RepoDownloadClassifier.classify(status: 503, error: nil), .serverError(503))

        // A network failure without an HTTP response is no longer encoded as 522.
        let offline = RepoDownloadClassifier.classify(status: 0, error: URLError(.notConnectedToInternet))
        XCTAssertEqual(offline, .deviceOffline)
        XCTAssertNotEqual(offline, .serverError(522))
        XCTAssertEqual(RepoDownloadClassifier.classify(status: nil, error: URLError(.timedOut)), .stalled)
        XCTAssertEqual(RepoDownloadClassifier.classify(status: 0, error: URLError(.cannotFindHost)), .unreachable(.cannotFindHost))
        XCTAssertEqual(RepoDownloadClassifier.classify(status: 0, error: URLError(.secureConnectionFailed)), .unreachable(.secureConnectionFailed))
        XCTAssertEqual(RepoDownloadClassifier.classify(status: 0, error: URLError(.cancelled)), .stalled)
    }

    func testFailureClassificationCategories() {
        XCTAssertEqual(RepoRefreshFailurePolicy.category(for: .absent(404), http522Treatment: .timeout), .deterministicAddressFailure)
        XCTAssertEqual(RepoRefreshFailurePolicy.category(for: .absent(410), http522Treatment: .timeout), .deterministicAddressFailure)
        XCTAssertEqual(RepoRefreshFailurePolicy.category(for: .absent(403), http522Treatment: .timeout), .permissionBlocked)
        XCTAssertEqual(RepoRefreshFailurePolicy.category(for: .absent(401), http522Treatment: .timeout), .permissionBlocked)
        XCTAssertEqual(RepoRefreshFailurePolicy.category(for: .absent(451), http522Treatment: .timeout), .permissionBlocked)
        XCTAssertEqual(RepoRefreshFailurePolicy.category(for: .absent(429), http522Treatment: .timeout), .rateLimited)
        XCTAssertEqual(RepoRefreshFailurePolicy.category(for: .serverError(500), http522Treatment: .timeout), .serverError)
        XCTAssertEqual(RepoRefreshFailurePolicy.category(for: .serverError(522), http522Treatment: .timeout), .timeout)
        XCTAssertEqual(RepoRefreshFailurePolicy.category(for: .serverError(522), http522Treatment: .websiteError), .serverError)
        XCTAssertEqual(RepoRefreshFailurePolicy.category(for: .deviceOffline, http522Treatment: .timeout), .deviceOffline)
        XCTAssertEqual(RepoRefreshFailurePolicy.category(for: .stalled, http522Treatment: .timeout), .timeout)
        XCTAssertEqual(RepoRefreshFailurePolicy.category(for: .unreachable(.cannotFindHost), http522Treatment: .timeout), .network)
        XCTAssertEqual(RepoRefreshFailurePolicy.issueCode(for: .absent(404)), .notFound)
        XCTAssertEqual(RepoRefreshFailurePolicy.issueCode(for: .serverError(503)), .serverError)
    }

    // MARK: - Disable policy

    func testDeterministic404And410AutoDisableAtThreshold() {
        let settings = RepoRefreshCounterSettings(
            timeoutAutoDisableEnabled: false,
            timeoutThreshold: 3,
            httpErrorAutoDisableEnabled: true,
            httpErrorThreshold: 2,
            http522Treatment: .timeout
        )
        var counters = RepoRefreshCounters()
        let first = RepoRefreshStatePolicy.applyFailure(category: .deterministicAddressFailure, statusCode: 404, counters: counters, settings: settings)
        XCTAssertEqual(first.counters.consecutiveHTTPErrorCount, 1)
        XCTAssertNil(first.autoDisableReason)
        counters = first.counters
        let second = RepoRefreshStatePolicy.applyFailure(category: .deterministicAddressFailure, statusCode: 410, counters: counters, settings: settings)
        XCTAssertEqual(second.counters.consecutiveHTTPErrorCount, 2)
        XCTAssertEqual(second.autoDisableReason, .autoHTTPError)
        XCTAssertEqual(second.counters.lastHTTPStatusCode, 410)
        XCTAssertTrue(second.didRecordFailure)
    }

    func testTransientRateLimitServerErrorAndDamagedContentNeverAutoDisable() {
        let settings = RepoRefreshCounterSettings(
            timeoutAutoDisableEnabled: true,
            timeoutThreshold: 2,
            httpErrorAutoDisableEnabled: true,
            httpErrorThreshold: 2,
            http522Treatment: .timeout
        )
        let seeded = RepoRefreshCounters(consecutiveTimeoutCount: 1, consecutiveHTTPErrorCount: 1, lastHTTPStatusCode: 404)
        for category in [RepoRefreshFailureCategory.rateLimited, .serverError, .contentDamaged, .cdnInconsistent, .permissionBlocked, .network] {
            let result = RepoRefreshStatePolicy.applyFailure(category: category, statusCode: 503, counters: seeded, settings: settings)
            XCTAssertNil(result.autoDisableReason, "\(category) must not auto-disable")
            XCTAssertEqual(result.counters.consecutiveTimeoutCount, 0)
            XCTAssertEqual(result.counters.consecutiveHTTPErrorCount, 0)
            XCTAssertNil(result.counters.lastHTTPStatusCode)
            XCTAssertTrue(result.didRecordFailure)
        }
    }

    func testDeviceOfflineDoesNotCountAsFailure() {
        let settings = RepoRefreshCounterSettings(
            timeoutAutoDisableEnabled: true,
            timeoutThreshold: 1,
            httpErrorAutoDisableEnabled: true,
            httpErrorThreshold: 1,
            http522Treatment: .timeout
        )
        let counters = RepoRefreshCounters(consecutiveTimeoutCount: 2, consecutiveHTTPErrorCount: 1, lastHTTPStatusCode: 404)
        let result = RepoRefreshStatePolicy.applyFailure(category: .deviceOffline, statusCode: nil, counters: counters, settings: settings)
        XCTAssertFalse(result.didRecordFailure)
        XCTAssertEqual(result.counters, counters)
        XCTAssertNil(result.autoDisableReason)
    }

    func testTimeoutThresholdAndManualDisablePreservation() {
        let settings = RepoRefreshCounterSettings(
            timeoutAutoDisableEnabled: true,
            timeoutThreshold: 2,
            httpErrorAutoDisableEnabled: false,
            httpErrorThreshold: 2,
            http522Treatment: .timeout
        )
        var counters = RepoRefreshCounters()
        counters = RepoRefreshStatePolicy.applyFailure(category: .timeout, statusCode: nil, counters: counters, settings: settings).counters
        let second = RepoRefreshStatePolicy.applyFailure(category: .timeout, statusCode: nil, counters: counters, settings: settings)
        XCTAssertEqual(second.autoDisableReason, .autoTimeout)

        XCTAssertEqual(RepoRefreshStatePolicy.resolvedDisableReason(current: .manual, suggested: .autoHTTPError), .manual)
        XCTAssertEqual(RepoRefreshStatePolicy.resolvedDisableReason(current: nil, suggested: .autoHTTPError), .autoHTTPError)
        XCTAssertEqual(RepoRefreshStatePolicy.resolvedDisableReason(current: .autoTimeout, suggested: nil), .autoTimeout)
    }

    // MARK: - Release / index validation

    private let goodHash = String(repeating: "a", count: 64)
    private let otherHash = String(repeating: "b", count: 64)

    private func sampleRelease(sha256Path: String = "main/binary-iphoneos-arm/Packages.xz", duplicateSha256: Bool = false) -> String {
        var lines = [
            "Origin: Example",
            "Label: Example Repo",
            "Suite: stable",
            "Version: 1.0",
            "Date: Fri, 17 May 2024 12:34:56 UTC",
            "Architectures: iphoneos-arm iphoneos-arm64",
            "Components: main",
            "Description: Example",
            "sha256:",
            " \(goodHash) 123 main/binary-iphoneos-arm/Packages",
            " \(otherHash) 45 \(sha256Path)"
        ]
        if duplicateSha256 {
            lines.append("sha256: \(goodHash) 1 duplicated")
        }
        return lines.joined(separator: "\n")
    }

    func testReleaseParsingAcceptsFieldContinuationsAndRejectsMalformedContent() throws {
        let document = try RepoReleaseDocument.parse(sampleRelease()).get()
        XCTAssertEqual(document.architectures, ["iphoneos-arm", "iphoneos-arm64"])
        XCTAssertEqual(document.preferredArchitecture(primary: "iphoneos-arm64", foreign: ["iphoneos-arm"]), "iphoneos-arm64")
        XCTAssertEqual(document.preferredArchitecture(primary: "x86_64", foreign: ["iphoneos-arm"]), "iphoneos-arm")
        XCTAssertNil(document.preferredArchitecture(primary: "x86_64", foreign: []))
        XCTAssertNotNil(document.date)
        XCTAssertEqual(document.digestFields["sha256"]?.components(separatedBy: "\n").count, 2)

        XCTAssertEqual(RepoReleaseDocument.parse(""), .failure(.empty))
        XCTAssertEqual(RepoReleaseDocument.parse("<html><body>404</body></html>"), .failure(.malformedLine))
        XCTAssertEqual(RepoReleaseDocument.parse("Label: x\u{0}y"), .failure(.containsNUL))
        XCTAssertEqual(RepoReleaseDocument.parse(sampleRelease(duplicateSha256: true)), .failure(.duplicateDigestField("sha256")))
    }

    func testDigestListMatchingSupportsRelativeSuffixPaths() throws {
        let document = try RepoReleaseDocument.parse(sampleRelease()).get()
        let list = RepoReleaseDigestList(field: document.digestFields["sha256"]!)
        XCTAssertNotNil(list)
        XCTAssertEqual(list?.entry(matching: "stable/main/binary-iphoneos-arm/Packages.xz")?.hash, otherHash)
        XCTAssertEqual(list?.entry(matching: "./main/binary-iphoneos-arm/Packages")?.hash, goodHash)
        XCTAssertNil(list?.entry(matching: "main/binary-iphoneos-arm64/Packages.xz"))
    }

    func testIndexVerifierMatchesDiffersUnlistedAndNoDigests() throws {
        let document = try RepoReleaseDocument.parse(sampleRelease()).get()
        let matched = RepoIndexVerifier.verify(release: document, fileName: "main/binary-iphoneos-arm/Packages.xz") { _ in self.otherHash }
        XCTAssertEqual(matched, .verified)

        let differs = RepoIndexVerifier.verify(release: document, fileName: "main/binary-iphoneos-arm/Packages.xz") { _ in self.goodHash }
        XCTAssertEqual(differs, .differs)

        let unlisted = RepoIndexVerifier.verify(release: document, fileName: "main/binary-iphoneos-arm64/Packages.xz") { _ in self.goodHash }
        XCTAssertEqual(unlisted, .unlisted)

        let noDigestRelease = "Origin: Example\nArchitectures: iphoneos-arm\nComponents: main\n"
        let noDigestsDoc = try RepoReleaseDocument.parse(noDigestRelease).get()
        let noDigests = RepoIndexVerifier.verify(release: noDigestsDoc, fileName: "Packages.xz") { _ in self.goodHash }
        XCTAssertEqual(noDigests, .noDigests)

        // Release with a digest field but no matching entry must not pass silently.
        let noMatch = RepoIndexVerifier.verify(release: document, fileName: "Packages.zst") { _ in self.goodHash }
        XCTAssertEqual(noMatch, .unlisted)
    }

    func testReleaseOutdatedComparisonUsesParsedDates() throws {
        let newer = try RepoReleaseDocument.parse(sampleRelease()).get()
        let olderText = sampleRelease().replacingOccurrences(of: "Fri, 17 May 2024 12:34:56 UTC", with: "Thu, 16 May 2024 12:34:56 UTC")
        let older = try RepoReleaseDocument.parse(olderText).get()
        XCTAssertNotNil(newer.date)
        XCTAssertNotNil(older.date)
        XCTAssertLessThan(older.date!, newer.date!)
    }

    // MARK: - Hash cache

    func testHashCacheStoreIsThreadSafe() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("RepoHashCacheTests-\(UUID().uuidString)")
        let fileURL = directory.appendingPathComponent("RepoHashCache.json")
        let store = RepoHashCacheStore(fileURL: fileURL)
        let repoURL = url("https://example.com/")
        let iterations = 100
        DispatchQueue.concurrentPerform(iterations: iterations) { index in
            let ext = "ext\(index)"
            store.store(hash: "hash-\(index)", hashType: "sha256", repoURL: repoURL, ext: ext)
            _ = store.storedHash(hashType: "sha256", repoURL: repoURL, ext: ext)
            _ = store.snapshot()
        }
        let snapshot = store.snapshot()
        XCTAssertEqual(snapshot["sha256"]?.count, iterations)
        for index in 0..<iterations {
            XCTAssertEqual(store.storedHash(hashType: "sha256", repoURL: repoURL, ext: "ext\(index)"), "hash-\(index)")
        }

        // A fresh store reads the persisted file.
        let reloaded = RepoHashCacheStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.storedHash(hashType: "sha256", repoURL: repoURL, ext: "ext0"), "hash-0")
        try? FileManager.default.removeItem(at: directory)
    }

    func testCacheCheckDetectsUnchangedPackages() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("RepoCacheCheckTests-\(UUID().uuidString)")
        let fileURL = directory.appendingPathComponent("RepoHashCache.json")
        let store = RepoHashCacheStore(fileURL: fileURL)
        let repoURL = url("https://example.com/")
        let document = try RepoReleaseDocument.parse(sampleRelease()).get()
        XCTAssertFalse(RepoRefreshCacheCheck.hasUnchangedPackages(release: document, repoURL: repoURL, hashCache: store, extensions: ["xz", ""]))

        store.store(hash: otherHash, hashType: "sha256", repoURL: repoURL, ext: "xz")
        XCTAssertTrue(RepoRefreshCacheCheck.hasUnchangedPackages(release: document, repoURL: repoURL, hashCache: store, extensions: ["xz", ""]))
        XCTAssertFalse(RepoRefreshCacheCheck.hasUnchangedPackages(release: document, repoURL: repoURL, hashCache: store, extensions: [""]))
        try? FileManager.default.removeItem(at: directory)
    }

    func testReportCodableRoundTrip() throws {
        let report = RepoRefreshReport(
            date: Date(timeIntervalSince1970: 100),
            duration: 1.5,
            succeeded: false,
            category: .cdnInconsistent,
            issues: [RepoRefreshIssue(code: .digestMismatch, statusCode: 200, message: "bad hash")]
        )
        let data = try JSONEncoder().encode(report)
        let decoded = try JSONDecoder().decode(RepoRefreshReport.self, from: data)
        XCTAssertEqual(decoded.category, .cdnInconsistent)
        XCTAssertEqual(decoded.issues.first?.code, .digestMismatch)
        XCTAssertEqual(decoded.issues.first?.statusCode, 200)
    }
}

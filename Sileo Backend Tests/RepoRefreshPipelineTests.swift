//
//  RepoRefreshPipelineTests.swift
//  Sileo Backend Tests
//

import XCTest
import Network
@testable import Sileo

private final class MockFetcher: RepoRefreshDownloading {
    struct Response {
        let status: Int
        let body: Data?
        let error: Error?

        static func ok(_ body: String) -> Response {
            Response(status: 200, body: Data(body.utf8), error: nil)
        }

        static func status(_ code: Int) -> Response {
            Response(status: code, body: nil, error: nil)
        }

        static func failure(_ error: Error) -> Response {
            Response(status: 0, body: nil, error: error)
        }
    }

    private let lock = NSLock()
    private var handlers: [(URL) -> Response]
    private(set) var requests: [URL] = []

    init(handler: @escaping (URL) -> Response) {
        self.handlers = [handler]
    }

    init(handlers: [(URL) -> Response]) {
        self.handlers = handlers
    }

    func download(
        _ request: URLRequest,
        session: RepoRefreshSession,
        onProgress: ((Double) -> Void)?,
        cancelToken: RepoRefreshCancelToken?
    ) -> RepoDownloadOutcome {
        guard let url = request.url else {
            return .failed(status: 0, error: nil)
        }
        lock.lock()
        requests.append(url)
        let handlers = self.handlers
        lock.unlock()
        var response = Response(status: 404, body: nil, error: nil)
        for handler in handlers {
            let candidate = handler(url)
            if candidate.status != 404 || candidate.body != nil {
                response = candidate
                break
            }
        }
        if let error = response.error {
            return .failed(status: response.status, error: error)
        }
        guard (200...299).contains(response.status) else {
            return .failed(status: response.status, error: nil)
        }
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("MockFetch-\(UUID().uuidString)")
        do {
            try (response.body ?? Data()).write(to: fileURL)
        } catch {
            return .failed(status: 0, error: error)
        }
        return .completed(status: response.status, fileURL: fileURL)
    }
}

final class RepoRefreshPipelineTests: XCTestCase {
    private func makeTempFile(_ content: String) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("RefreshTest-\(UUID().uuidString)")
        try? Data(content.utf8).write(to: url)
        return url
    }

    private func digest(_ content: String) -> String {
        let url = makeTempFile(content)
        defer { try? FileManager.default.removeItem(at: url) }
        return url.hash(ofType: .sha256) ?? ""
    }

    private func release(
        architectures: String = "iphoneos-arm64",
        components: String = "main",
        digests: [(path: String, content: String)]
    ) -> String {
        var lines = [
            "Origin: Example",
            "Label: Example Repo",
            "Suite: stable",
            "Date: Fri, 17 May 2024 12:34:56 UTC",
            "Architectures: \(architectures)",
            "Components: \(components)",
            "sha256:"
        ]
        for entry in digests {
            lines.append(" \(digest(entry.content)) \(entry.content.utf8.count) \(entry.path)")
        }
        return lines.joined(separator: "\n")
    }

    private func makeRequest(
        components: [String] = ["main"],
        architectures: [String] = ["iphoneos-arm64"],
        primary: String = "iphoneos-arm64",
        extensions: [String] = ["xz", "bz2", ""],
        preferredSuffix: String? = "xz"
    ) -> RepoRefreshPipelineRequest {
        RepoRefreshPipelineRequest(
            baseURL: URL(string: "https://repo.example/")!,
            isFlat: false,
            components: components,
            architectures: architectures,
            primaryArchitecture: primary,
            foreignArchitectures: [],
            extensions: extensions,
            preferredSuffix: preferredSuffix,
            force: true,
            http522Treatment: .timeout,
            storedReleaseDate: nil,
            lastModified: nil
        )
    }

    private func runPipeline(
        fetcher: MockFetcher,
        request: RepoRefreshPipelineRequest,
        session: RepoRefreshSession = RepoRefreshSession(url: URL(string: "https://repo.example/")!),
        onCommit: (([URL], String) -> Void)? = nil
    ) -> RepoRefreshPipelineResult {
        var io = RepoRefreshPipelineIO()
        io.decompress = { url, _ in url }
        io.commitPackages = { urls, suffix, _, _ in
            onCommit?(urls, suffix)
            return true
        }
        return RepoRefreshPipeline(fetcher: fetcher).refresh(request: request, session: session, io: io)
    }

    // MARK: - A2/A3 pipeline behaviour

    func testStalePreferredIndexYieldsToListedSuffixAndIsNotRemembered() {
        let goodIndex = "Package: com.example.good\nVersion: 1.0\n"
        let staleIndex = "Package: com.example.stale\nVersion: 0.1\n"
        let releaseText = release(digests: [
            ("main/binary-iphoneos-arm64/Packages.xz", goodIndex),
            ("main/binary-iphoneos-arm64/Packages.bz2", goodIndex)
        ])
        let fetcher = MockFetcher { url in
            switch url.path {
            case "/dists/stable/Release":
                return .ok(releaseText)
            case "/dists/stable/main/binary-iphoneos-arm64/Packages.xz":
                return .ok(staleIndex)
            case "/dists/stable/main/binary-iphoneos-arm64/Packages.bz2":
                return .ok(goodIndex)
            default:
                return .status(404)
            }
        }
        let request = RepoRefreshPipelineRequest(
            baseURL: URL(string: "https://repo.example/dists/stable/")!,
            isFlat: false,
            components: ["main"],
            architectures: ["iphoneos-arm64"],
            primaryArchitecture: "iphoneos-arm64",
            foreignArchitectures: [],
            extensions: ["xz", "bz2", ""],
            preferredSuffix: "xz",
            force: true,
            http522Treatment: .timeout,
            storedReleaseDate: nil,
            lastModified: nil
        )
        var committedSuffix: String?
        var committedCount = 0
        let result = runPipeline(fetcher: fetcher, request: request) { urls, suffix in
            committedSuffix = suffix
            committedCount = urls.count
        }
        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(result.report.category, nil)
        XCTAssertEqual(committedSuffix, "bz2")
        XCTAssertEqual(committedCount, 1)
        // The stand-in suffix must not replace the preferred one.
        XCTAssertNil(result.rememberedSuffix)
        let paths = Set(fetcher.requests.map { $0.path })
        XCTAssertTrue(paths.contains("/dists/stable/main/binary-iphoneos-arm64/Packages.bz2"))
    }

    func testUnlistedPreferredYieldsToListedSuffixAndRemembersIt() {
        let goodIndex = "Package: com.example.good\nVersion: 1.0\n"
        let releaseText = release(digests: [("main/binary-iphoneos-arm64/Packages.bz2", goodIndex)])
        let fetcher = MockFetcher { url in
            switch url.path {
            case "/dists/stable/Release":
                return .ok(releaseText)
            case "/dists/stable/main/binary-iphoneos-arm64/Packages.xz":
                return .ok("Package: com.example.old\nVersion: 0.1\n")
            case "/dists/stable/main/binary-iphoneos-arm64/Packages.bz2":
                return .ok(goodIndex)
            default:
                return .status(404)
            }
        }
        let request = RepoRefreshPipelineRequest(
            baseURL: URL(string: "https://repo.example/dists/stable/")!,
            isFlat: false,
            components: ["main"],
            architectures: ["iphoneos-arm64"],
            primaryArchitecture: "iphoneos-arm64",
            foreignArchitectures: [],
            extensions: ["xz", "bz2", ""],
            preferredSuffix: "xz",
            force: true,
            http522Treatment: .timeout,
            storedReleaseDate: nil,
            lastModified: nil
        )
        var committedSuffix: String?
        let result = runPipeline(fetcher: fetcher, request: request) { _, suffix in
            committedSuffix = suffix
        }
        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(committedSuffix, "bz2")
        XCTAssertEqual(result.rememberedSuffix, "bz2")
    }

    func testAllCandidatesStaleKeepsDataAndReportsCdnInconsistent() {
        let goodIndex = "Package: com.example.good\nVersion: 1.0\n"
        let staleIndex = "Package: com.example.stale\nVersion: 0.1\n"
        let releaseText = release(digests: [("main/binary-iphoneos-arm64/Packages.xz", goodIndex)])
        let fetcher = MockFetcher { url in
            switch url.path {
            case "/dists/stable/Release":
                return .ok(releaseText)
            case "/dists/stable/main/binary-iphoneos-arm64/Packages.xz":
                return .ok(staleIndex)
            default:
                return .status(404)
            }
        }
        let request = RepoRefreshPipelineRequest(
            baseURL: URL(string: "https://repo.example/dists/stable/")!,
            isFlat: false,
            components: ["main"],
            architectures: ["iphoneos-arm64"],
            primaryArchitecture: "iphoneos-arm64",
            foreignArchitectures: [],
            extensions: ["xz"],
            preferredSuffix: "xz",
            force: true,
            http522Treatment: .timeout,
            storedReleaseDate: nil,
            lastModified: nil
        )
        var didCommit = false
        let result = runPipeline(fetcher: fetcher, request: request) { _, _ in
            didCommit = true
        }
        XCTAssertFalse(result.succeeded)
        XCTAssertEqual(result.failure?.category, .cdnInconsistent)
        XCTAssertEqual(result.report.issues.first?.code, .digestMismatch)
        XCTAssertFalse(didCommit)
        XCTAssertFalse(result.packagesUpdated)
    }

    func testReleaseAndPreferredIndexAreRequestedInParallel() {
        let goodIndex = "Package: com.example.good\nVersion: 1.0\n"
        let releaseText = release(digests: [("main/binary-iphoneos-arm64/Packages.xz", goodIndex)])
        let lock = NSLock()
        var sawRelease = false
        var sawIndex = false
        let releaseSemaphore = DispatchSemaphore(value: 0)
        let indexSemaphore = DispatchSemaphore(value: 0)
        let fetcher = MockFetcher { url in
            switch url.path {
            case "/dists/stable/Release":
                lock.lock()
                let first = !sawRelease
                sawRelease = true
                lock.unlock()
                if first { releaseSemaphore.signal() }
                _ = indexSemaphore.wait(timeout: .now() + 2)
                return .ok(releaseText)
            case "/dists/stable/main/binary-iphoneos-arm64/Packages.xz":
                lock.lock()
                let first = !sawIndex
                sawIndex = true
                lock.unlock()
                if first { indexSemaphore.signal() }
                _ = releaseSemaphore.wait(timeout: .now() + 2)
                return .ok(goodIndex)
            default:
                return .status(404)
            }
        }
        let request = RepoRefreshPipelineRequest(
            baseURL: URL(string: "https://repo.example/dists/stable/")!,
            isFlat: false,
            components: ["main"],
            architectures: ["iphoneos-arm64"],
            primaryArchitecture: "iphoneos-arm64",
            foreignArchitectures: [],
            extensions: ["xz"],
            preferredSuffix: "xz",
            force: true,
            http522Treatment: .timeout,
            storedReleaseDate: nil,
            lastModified: nil
        )
        let result = runPipeline(fetcher: fetcher, request: request)
        lock.lock()
        let both = sawRelease && sawIndex
        lock.unlock()
        XCTAssertTrue(both)
        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(result.rememberedSuffix, "xz")
    }

    func testMultiComponentIndexIsVerifiedAndMergedInOrder() {
        let mainIndex = "Package: com.example.main\nVersion: 1.0\n"
        let extraIndex = "Package: com.example.extra\nVersion: 2.0\n"
        let releaseText = release(
            components: "main extra",
            digests: [
                ("main/binary-iphoneos-arm64/Packages.xz", mainIndex),
                ("extra/binary-iphoneos-arm64/Packages.xz", extraIndex)
            ]
        )
        let fetcher = MockFetcher { url in
            switch url.path {
            case "/dists/stable/Release":
                return .ok(releaseText)
            case "/dists/stable/main/binary-iphoneos-arm64/Packages.xz":
                return .ok(mainIndex)
            case "/dists/stable/extra/binary-iphoneos-arm64/Packages.xz":
                return .ok(extraIndex)
            default:
                return .status(404)
            }
        }
        let request = RepoRefreshPipelineRequest(
            baseURL: URL(string: "https://repo.example/dists/stable/")!,
            isFlat: false,
            components: ["main", "extra"],
            architectures: ["iphoneos-arm64"],
            primaryArchitecture: "iphoneos-arm64",
            foreignArchitectures: [],
            extensions: ["xz"],
            preferredSuffix: "xz",
            force: true,
            http522Treatment: .timeout,
            storedReleaseDate: nil,
            lastModified: nil
        )
        var committedContents: [String] = []
        let result = runPipeline(fetcher: fetcher, request: request) { urls, suffix in
            committedContents = urls.compactMap { try? String(contentsOf: $0, encoding: .utf8) }
            XCTAssertEqual(suffix, "xz")
        }
        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(committedContents.count, 2)
        XCTAssertEqual(committedContents[0], mainIndex)
        XCTAssertEqual(committedContents[1], extraIndex)
    }

    func testArchitectureFallbackUsesNextCandidateGroup() {
        let goodIndex = "Package: com.example.legacy\nVersion: 1.0\n"
        let releaseText = release(
            architectures: "iphoneos-arm",
            digests: [("main/binary-iphoneos-arm/Packages.xz", goodIndex)]
        )
        // The Release only offers iphoneos-arm. The arm64 directory may be
        // requested once by the parallel prefetch that races the Release,
        // but no probing pass asks for it again.
        let fetcher = MockFetcher { url in
            switch url.path {
            case "/dists/stable/Release":
                return .ok(releaseText)
            case "/dists/stable/main/binary-iphoneos-arm/Packages.xz":
                return .ok(goodIndex)
            default:
                return .status(404)
            }
        }
        let request = RepoRefreshPipelineRequest(
            baseURL: URL(string: "https://repo.example/dists/stable/")!,
            isFlat: false,
            components: ["main"],
            architectures: ["iphoneos-arm64", "iphoneos-arm"],
            primaryArchitecture: "iphoneos-arm64",
            foreignArchitectures: ["iphoneos-arm"],
            extensions: ["xz"],
            preferredSuffix: "xz",
            force: true,
            http522Treatment: .timeout,
            storedReleaseDate: nil,
            lastModified: nil
        )
        let result = runPipeline(fetcher: fetcher, request: request)
        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(result.preferredArchitecture, "iphoneos-arm")
        let arm64Requests = fetcher.requests.filter { $0.path.contains("binary-iphoneos-arm64") }
        XCTAssertLessThanOrEqual(arm64Requests.count, 1)
    }

    // MARK: - A4 host reachability

    func testHostUnreachableWhenNoRequestAnsweredButNotWhenOffline() {
        let unreachable = MockFetcher { _ in .failure(URLError(.cannotFindHost)) }
        let request = RepoRefreshPipelineRequest(
            baseURL: URL(string: "https://repo.example/dists/stable/")!,
            isFlat: false,
            components: ["main"],
            architectures: ["iphoneos-arm64"],
            primaryArchitecture: "iphoneos-arm64",
            foreignArchitectures: [],
            extensions: ["xz"],
            preferredSuffix: "xz",
            force: true,
            http522Treatment: .timeout,
            storedReleaseDate: nil,
            lastModified: nil
        )
        let unreachableResult = runPipeline(fetcher: unreachable, request: request)
        XCTAssertFalse(unreachableResult.succeeded)
        XCTAssertTrue(unreachableResult.hostUnreachable)
        XCTAssertFalse(unreachableResult.deviceOffline)

        let offline = MockFetcher { _ in .failure(URLError(.notConnectedToInternet)) }
        let offlineResult = runPipeline(fetcher: offline, request: request)
        XCTAssertFalse(offlineResult.succeeded)
        XCTAssertFalse(offlineResult.hostUnreachable)
        XCTAssertTrue(offlineResult.deviceOffline)
        XCTAssertEqual(offlineResult.failure?.category, .deviceOffline)

        let serverError = MockFetcher { _ in .status(503) }
        let answeredResult = runPipeline(fetcher: serverError, request: request)
        XCTAssertFalse(answeredResult.succeeded)
        XCTAssertFalse(answeredResult.hostUnreachable)
    }

    func testCoordinatorSkipsSameHostAfterUnreachableAndKeepsOtherHosts() {
        let coordinator = RepoRefreshCoordinator(
            queue: DispatchQueue(label: "coordinator-test-\(UUID().uuidString)"),
            runnerQueue: DispatchQueue.global(qos: .userInitiated)
        )
        let done = expectation(description: "round finished")
        let lock = NSLock()
        var ran: [String] = []
        var skipped: [String] = []
        let report = RepoRefreshReport(duration: 0.1, succeeded: false, category: .network)

        func job(_ string: String, unreachable: Bool) -> RepoRefreshCoordinator.Job {
            return RepoRefreshCoordinator.Job(
                url: URL(string: string)!,
                previousReport: nil,
                run: { _ in
                    lock.lock()
                    ran.append(string)
                    lock.unlock()
                    return RepoRefreshCoordinatorOutcome(
                        report: report,
                        hostUnreachable: unreachable,
                        packagesUpdated: false
                    )
                },
                complete: { _ in },
                skip: {
                    lock.lock()
                    skipped.append(string)
                    lock.unlock()
                }
            )
        }

        let limits = RepoRefreshScheduler.Limits(stall: 5, kill: 5, total: 5, base: 1, hardMax: 1)
        coordinator.start(
            jobs: [
                job("https://dead.example/a/", unreachable: true),
                job("https://dead.example/b/", unreachable: true),
                job("https://alive.example/c/", unreachable: false)
            ],
            limits: limits,
            onIdle: { _ in done.fulfill() }
        )
        wait(for: [done], timeout: 5)
        lock.lock()
        let ranCopy = ran
        let skippedCopy = skipped
        lock.unlock()
        XCTAssertEqual(ranCopy.filter { $0.contains("dead.example") }.count, 1)
        XCTAssertEqual(skippedCopy, ["https://dead.example/b/"])
        XCTAssertTrue(ranCopy.contains("https://alive.example/c/"))
    }

    // MARK: - A5 heartbeat

    func testSessionBeatingKeepsActivityFresh() {
        let session = RepoRefreshSession(url: URL(string: "https://repo.example/")!)
        let initial = session.flight.lastActivity
        let started = expectation(description: "work started")
        let finished = expectation(description: "work finished")
        DispatchQueue.global(qos: .userInitiated).async {
            started.fulfill()
            session.beating {
                Thread.sleep(forTimeInterval: 1.4)
            }
            finished.fulfill()
        }
        wait(for: [started], timeout: 2)
        Thread.sleep(forTimeInterval: 1.2)
        XCTAssertGreaterThan(session.flight.lastActivity, initial)
        wait(for: [finished], timeout: 3)
    }

    // MARK: - A6 selection / disable policy regression

    func testSelectionPolicyMatchesExistingModes() {
        XCTAssertTrue(RepoRefreshSelectionPolicy.includes(disableReason: nil, mode: .activeOnly))
        XCTAssertFalse(RepoRefreshSelectionPolicy.includes(disableReason: .manual, mode: .activeOnly))
        XCTAssertFalse(RepoRefreshSelectionPolicy.includes(disableReason: .autoHTTPError, mode: .activeOnly))
        XCTAssertTrue(RepoRefreshSelectionPolicy.includes(disableReason: .autoHTTPError, mode: .activeAndAutoDisabled))
        XCTAssertTrue(RepoRefreshSelectionPolicy.includes(disableReason: .autoTimeout, mode: .activeAndAutoDisabled))
        XCTAssertFalse(RepoRefreshSelectionPolicy.includes(disableReason: .manual, mode: .activeAndAutoDisabled))
        XCTAssertTrue(RepoRefreshSelectionPolicy.includes(disableReason: .manual, mode: .explicit))
    }

    func testHTTP403And429NeverAutoDisableEvenAtThreshold() {
        let settings = RepoRefreshCounterSettings(
            timeoutAutoDisableEnabled: false,
            timeoutThreshold: 2,
            httpErrorAutoDisableEnabled: true,
            httpErrorThreshold: 1,
            http522Treatment: .timeout
        )
        for category in [RepoRefreshFailureCategory.permissionBlocked, .rateLimited, .serverError, .cdnInconsistent] {
            var counters = RepoRefreshCounters()
            for _ in 0..<3 {
                let result = RepoRefreshStatePolicy.applyFailure(category: category, statusCode: 403, counters: counters, settings: settings)
                XCTAssertNil(result.autoDisableReason)
                counters = result.counters
                XCTAssertEqual(counters.consecutiveHTTPErrorCount, 0)
            }
        }
    }

    // MARK: - A2/A3 round summary and cancellation

    func testCoordinatorSummaryCountsSuccessesAndTimeouts() {
        let coordinator = RepoRefreshCoordinator(
            queue: DispatchQueue(label: "coordinator-summary-\(UUID().uuidString)"),
            runnerQueue: DispatchQueue.global(qos: .userInitiated)
        )
        let done = expectation(description: "round finished")
        let captured = LockedBox<RepoRefreshRoundSummary?>(nil)
        let successReport = RepoRefreshReport(duration: 0.1, succeeded: true)
        let timeoutReport = RepoRefreshReport(duration: 0.1, succeeded: false, category: .timeout)
        let failureReport = RepoRefreshReport(duration: 0.1, succeeded: false, category: .network)

        func job(_ string: String, report: RepoRefreshReport) -> RepoRefreshCoordinator.Job {
            RepoRefreshCoordinator.Job(
                url: URL(string: string)!,
                previousReport: nil,
                run: { _ in
                    RepoRefreshCoordinatorOutcome(report: report, hostUnreachable: false, packagesUpdated: false)
                },
                complete: { _ in },
                skip: {}
            )
        }

        let limits = RepoRefreshScheduler.Limits(stall: 5, kill: 5, total: 30, base: 2, hardMax: 4)
        coordinator.start(
            jobs: [
                job("https://a.example/", report: successReport),
                job("https://b.example/", report: timeoutReport),
                job("https://c.example/", report: timeoutReport),
                job("https://d.example/", report: timeoutReport),
                job("https://e.example/", report: failureReport)
            ],
            limits: limits,
            onIdle: { summary in
                captured.value = summary
                done.fulfill()
            }
        )
        wait(for: [done], timeout: 5)
        let summary = captured.value
        XCTAssertEqual(summary, RepoRefreshRoundSummary(completed: 5, succeeded: 1, timedOut: 3))
        XCTAssertTrue(RepoRefreshRoundPolicy.isCongested(summary!))
    }

    func testCoordinatorLimitsSourcesPerHostAndReleasesSlots() {
        let coordinator = RepoRefreshCoordinator(
            queue: DispatchQueue(label: "coordinator-host-\(UUID().uuidString)"),
            runnerQueue: DispatchQueue.global(qos: .userInitiated)
        )
        let done = expectation(description: "round finished")
        let firstThree = expectation(description: "first three started")
        firstThree.expectedFulfillmentCount = 3
        let fourth = expectation(description: "fourth started after a slot was released")
        let allStarted = expectation(description: "all sources started")
        allStarted.expectedFulfillmentCount = 5
        let release = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var running = 0
        var maxRunning = 0
        var startedCount = 0
        let report = RepoRefreshReport(duration: 0.05, succeeded: true)

        func job(_ index: Int) -> RepoRefreshCoordinator.Job {
            RepoRefreshCoordinator.Job(
                url: URL(string: "https://same.example/\(index)/")!,
                previousReport: nil,
                run: { _ in
                    lock.lock()
                    running += 1
                    startedCount += 1
                    let count = startedCount
                    maxRunning = max(maxRunning, running)
                    lock.unlock()
                    allStarted.fulfill()
                    if count <= 3 {
                        firstThree.fulfill()
                    }
                    if count == 4 {
                        fourth.fulfill()
                    }
                    release.wait()
                    lock.lock()
                    running -= 1
                    lock.unlock()
                    return RepoRefreshCoordinatorOutcome(report: report, hostUnreachable: false, packagesUpdated: false)
                },
                complete: { _ in },
                skip: {}
            )
        }

        let limits = RepoRefreshScheduler.Limits(stall: 5, kill: 5, total: 30, base: 6, hardMax: 6, hostLimit: 3)
        coordinator.start(jobs: (0..<5).map(job), limits: limits, onIdle: { _ in done.fulfill() })

        wait(for: [firstThree], timeout: 5)
        lock.lock()
        XCTAssertEqual(running, 3)
        XCTAssertEqual(startedCount, 3)
        lock.unlock()

        // Releasing one source must let exactly one more same-host source start.
        release.signal()
        wait(for: [fourth], timeout: 5)
        release.signal()
        wait(for: [allStarted], timeout: 5)
        release.signal()
        release.signal()
        release.signal()
        wait(for: [done], timeout: 5)

        lock.lock()
        XCTAssertLessThanOrEqual(maxRunning, 3)
        XCTAssertEqual(startedCount, 5)
        lock.unlock()
    }

    func testCancelledRefreshReportsTimeoutAndLeavesCacheUntouched() {
        let fetcher = BlockingFetcher()
        let session = RepoRefreshSession(url: URL(string: "https://repo.example/")!)
        let request = makeRequest()
        let flags = LockedBox<(committed: Bool, storedRelease: Bool)>((false, false))
        var io = RepoRefreshPipelineIO()
        io.decompress = { url, _ in url }
        io.commitPackages = { _, _, _, _ in
            flags.update { $0.committed = true }
            return true
        }
        io.storeRelease = { _ in
            flags.update { $0.storedRelease = true }
        }
        let resultBox = LockedBox<RepoRefreshPipelineResult?>(nil)
        let finished = expectation(description: "pipeline finished")
        DispatchQueue.global(qos: .userInitiated).async {
            let result = RepoRefreshPipeline(fetcher: fetcher).refresh(request: request, session: session, io: io)
            resultBox.value = result
            finished.fulfill()
        }

        let limits = RepoRefreshScheduler.Limits(stall: 0.5, kill: 1.0, total: 10, base: 2, hardMax: 2)
        let deadline = Date().addingTimeInterval(5)
        while resultBox.value == nil && Date() < deadline {
            let decision = RepoRefreshScheduler.decide(inFlight: [session.flight], now: Date(), limits: limits)
            if decision.kill.contains(session.url) {
                session.cancel()
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        wait(for: [finished], timeout: 5)

        let result = resultBox.value
        XCTAssertEqual(result?.failure?.category, .timeout)
        XCTAssertEqual(result?.report.category, .timeout)
        XCTAssertEqual(result?.report.issues.first?.code, .timeout)
        XCTAssertFalse(result?.succeeded ?? true)
        XCTAssertFalse(flags.value.committed, "a cancelled refresh must not replace the cached package index")
        XCTAssertFalse(flags.value.storedRelease, "a cancelled refresh must not replace the cached Release")
        XCTAssertGreaterThanOrEqual(fetcher.downloadCount, 1)
    }

    // MARK: - A1 state store

    func testStateStoreLoadsLegacyFormatAndRoundTrips() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("RepoRefreshStateTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("repo-refresh-state.json")
        let legacy = """
        {
          "https://legacy.example/|./|": {
            "disableReason": "autoHTTPError",
            "consecutiveHTTPErrorCount": 2,
            "lastHTTPStatusCode": 404,
            "lastRefreshAt": "2024-05-17T12:34:56Z",
            "lastFailureReason": "legacy failure"
          },
          "https://other.example/|./|": {
            "disableReason": "manual",
            "consecutiveTimeoutCount": 0,
            "consecutiveHTTPErrorCount": 0
          }
        }
        """
        try Data(legacy.utf8).write(to: fileURL)

        let store = RepoRefreshStateStore(fileURL: fileURL)
        let legacyState = store.state(forKey: "https://legacy.example/|./|")
        XCTAssertEqual(legacyState.disableReason, .autoHTTPError)
        XCTAssertEqual(legacyState.lastHTTPStatusCode, 404)
        XCTAssertEqual(legacyState.lastFailureReason, "legacy failure")
        XCTAssertNotNil(legacyState.lastRefreshAt)
        XCTAssertNil(legacyState.lastReport)
        XCTAssertNil(legacyState.preferredIndexSuffix)

        store.update(forKey: "https://legacy.example/|./|") { state in
            state.preferredIndexSuffix = "bz2"
            state.lastReport = RepoRefreshReport(
                date: Date(timeIntervalSince1970: 100),
                duration: 1,
                succeeded: false,
                category: .deterministicAddressFailure,
                issues: [RepoRefreshIssue(code: .notFound, statusCode: 404, message: "404")]
            )
        }
        store.remove(forKey: "https://other.example/|./|")

        let reloaded = RepoRefreshStateStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.state(forKey: "https://legacy.example/|./|").preferredIndexSuffix, "bz2")
        XCTAssertEqual(reloaded.state(forKey: "https://legacy.example/|./|").lastReport?.issues.first?.code, .notFound)
        XCTAssertNil(reloaded.state(forKey: "https://other.example/|./|").disableReason)

        reloaded.prune(validKeys: ["https://legacy.example/|./|"])
        XCTAssertNil(reloaded.state(forKey: "https://other.example/|./|").lastReport)

        let concurrent = RepoRefreshStateStore(fileURL: fileURL)
        DispatchQueue.concurrentPerform(iterations: 50) { index in
            concurrent.update(forKey: "key-\(index)") { state in
                state.consecutiveTimeoutCount = index
            }
            _ = concurrent.state(forKey: "key-\(index)")
        }
        XCTAssertEqual(concurrent.state(forKey: "key-7").consecutiveTimeoutCount, 7)
    }

    // MARK: - A7 disabled source classification

    func testDisabledSourceClassificationAndLegacyFallback() {
        let now = Date(timeIntervalSince1970: 500)
        let addressReport = RepoRefreshReport(
            date: now,
            duration: 1,
            succeeded: false,
            category: .deterministicAddressFailure,
            issues: [RepoRefreshIssue(code: .notFound, statusCode: 404, message: "gone")]
        )
        let addressInput = RepoDisabledSourceClassifier.Input(
            disableReason: .autoHTTPError,
            lastHTTPStatusCode: 404,
            lastReport: addressReport,
            disabledAt: now,
            lastFailureReason: "gone",
            lastRefreshAt: now
        )
        let address = RepoDisabledSourceClassifier.presentation(for: addressInput)
        XCTAssertEqual(address.category, .addressFailure)
        XCTAssertEqual(address.statusCode, 404)
        XCTAssertEqual(address.reason, "gone")
        XCTAssertEqual(address.date, now)

        // Legacy state: no report, only status code.
        let legacyInput = RepoDisabledSourceClassifier.Input(
            disableReason: .autoHTTPError,
            lastHTTPStatusCode: 410,
            lastReport: nil,
            disabledAt: now,
            lastFailureReason: "HTTP 410",
            lastRefreshAt: now
        )
        XCTAssertEqual(RepoDisabledSourceClassifier.category(for: legacyInput), .addressFailure)
        XCTAssertEqual(RepoDisabledSourceClassifier.reason(for: legacyInput), "HTTP 410")

        let manual = RepoDisabledSourceClassifier.Input(
            disableReason: .manual,
            lastHTTPStatusCode: 404,
            lastReport: nil,
            disabledAt: now
        )
        XCTAssertEqual(RepoDisabledSourceClassifier.category(for: manual), .manual)

        let timeout = RepoDisabledSourceClassifier.Input(
            disableReason: .autoTimeout,
            lastHTTPStatusCode: nil,
            lastReport: nil,
            disabledAt: now
        )
        XCTAssertEqual(RepoDisabledSourceClassifier.category(for: timeout), .timeout)

        let otherHTTP = RepoDisabledSourceClassifier.Input(
            disableReason: .autoHTTPError,
            lastHTTPStatusCode: 503,
            lastReport: nil,
            disabledAt: now
        )
        XCTAssertEqual(RepoDisabledSourceClassifier.category(for: otherHTTP), .other)
        XCTAssertEqual(RepoDisabledSourceClassifier.presentation(for: otherHTTP).reason, "HTTP 503")
        XCTAssertEqual(RepoDisabledSourceClassifier.presentation(for: otherHTTP).date, now)
    }

    // MARK: - Repo index candidate helpers

    func testRepoIndexCandidateGroupsFollowReleaseArchitecturesAndComponents() throws {
        let previous = UserDefaults.standard.object(forKey: "preferredArch_https://repo.example/") as? String
        defer {
            if let previous = previous {
                UserDefaults.standard.setValue(previous, forKey: "preferredArch_https://repo.example/")
            } else {
                UserDefaults.standard.removeObject(forKey: "preferredArch_https://repo.example/")
            }
        }
        let repo = Repo()
        repo.rawURL = "https://repo.example/"
        repo.suite = "stable"
        repo.components = ["main", "extra"]
        repo.preferredArch = "iphoneos-arm64"

        let withoutRelease = repo.indexCandidateURLs(
            release: nil,
            architectures: ["iphoneos-arm64", "iphoneos-arm"]
        )
        XCTAssertEqual(withoutRelease.count, 2)
        XCTAssertEqual(withoutRelease[0].count, 2)
        XCTAssertTrue(withoutRelease[0][0].absoluteString.hasSuffix("/dists/stable/main/binary-iphoneos-arm64/Packages"))
        XCTAssertTrue(withoutRelease[0][1].absoluteString.hasSuffix("/dists/stable/extra/binary-iphoneos-arm64/Packages"))

        let releaseText = "Origin: Example\nArchitectures: iphoneos-arm\nComponents: main extra\n"
        let releaseDoc = try RepoReleaseDocument.parse(releaseText).get()
        let withRelease = repo.indexCandidateURLs(
            release: releaseDoc,
            architectures: ["iphoneos-arm64", "iphoneos-arm"]
        )
        XCTAssertEqual(withRelease.count, 1)
        XCTAssertTrue(withRelease[0][0].absoluteString.hasSuffix("/dists/stable/main/binary-iphoneos-arm/Packages"))
        XCTAssertEqual(repo.preferredArch, "iphoneos-arm64")
        XCTAssertTrue(repo.packagesURL(arch: repo.preferredArch)?.absoluteString.hasSuffix("/dists/stable/main/binary-iphoneos-arm64/Packages") ?? false)
    }

    // MARK: - Explicit source refresh priority

    private func priorityJob(
        _ string: String,
        report: RepoRefreshReport = RepoRefreshReport(duration: 0.05, succeeded: true),
        onStart: (() -> Void)? = nil,
        onComplete: @escaping () -> Void = {}
    ) -> RepoRefreshCoordinator.Job {
        RepoRefreshCoordinator.Job(
            url: URL(string: string)!,
            previousReport: nil,
            run: { _ in
                onStart?()
                return RepoRefreshCoordinatorOutcome(report: report, hostUnreachable: false, packagesUpdated: false)
            },
            complete: { _ in onComplete() },
            skip: {}
        )
    }

    private func priorityRequest(
        _ string: String,
        report: RepoRefreshReport = RepoRefreshReport(duration: 0.05, succeeded: true),
        onStart: @escaping () -> Void = {},
        onComplete: @escaping () -> Void = {},
        onObserveComplete: @escaping () -> Void = {},
        onObserveSkip: @escaping () -> Void = {}
    ) -> RepoRefreshCoordinator.PriorityRequest {
        RepoRefreshCoordinator.PriorityRequest(
            url: URL(string: string)!,
            run: { _ in
                onStart()
                return RepoRefreshCoordinatorOutcome(report: report, hostUnreachable: false, packagesUpdated: false)
            },
            complete: { _ in onComplete() },
            skip: {},
            observeComplete: { _ in onObserveComplete() },
            observeSkip: { onObserveSkip() }
        )
    }

    func testPriorityRequestStartsAheadOfPendingNormalSources() {
        let coordinator = RepoRefreshCoordinator(
            queue: DispatchQueue(label: "coordinator-priority-\(UUID().uuidString)"),
            runnerQueue: DispatchQueue.global(qos: .userInitiated)
        )
        let release = DispatchSemaphore(value: 0)
        let firstStarted = expectation(description: "first normal source started")
        let priorityStarted = expectation(description: "priority source started")
        let priorityCompleted = expectation(description: "priority source completed")
        let done = expectation(description: "round finished")
        let order = LockedBox<[String]>([])

        let blockingJob = RepoRefreshCoordinator.Job(
            url: URL(string: "https://a.example/")!,
            previousReport: nil,
            run: { _ in
                order.update { $0.append("https://a.example/") }
                firstStarted.fulfill()
                release.wait()
                return RepoRefreshCoordinatorOutcome(
                    report: RepoRefreshReport(duration: 0.05, succeeded: true),
                    hostUnreachable: false,
                    packagesUpdated: false
                )
            },
            complete: { _ in },
            skip: {}
        )
        let limits = RepoRefreshScheduler.Limits(stall: 5, kill: 5, total: 30, base: 1, hardMax: 1)
        coordinator.start(
            jobs: [
                blockingJob,
                priorityJob("https://b.example/", onStart: { order.update { $0.append("https://b.example/") } }),
                priorityJob("https://c.example/", onStart: { order.update { $0.append("https://c.example/") } })
            ],
            limits: limits,
            onIdle: { _ in done.fulfill() }
        )
        wait(for: [firstStarted], timeout: 5)

        coordinator.submitPriority([
            priorityRequest(
                "https://manual.example/",
                onStart: {
                    order.update { $0.append("https://manual.example/") }
                    priorityStarted.fulfill()
                },
                onComplete: { priorityCompleted.fulfill() }
            )
        ], onRejected: { XCTFail("active round must accept priority requests") })

        wait(for: [priorityStarted, priorityCompleted], timeout: 5)
        release.signal()
        wait(for: [done], timeout: 5)

        let observed = order.value
        XCTAssertEqual(observed.first, "https://a.example/")
        XCTAssertEqual(observed[1], "https://manual.example/")
        XCTAssertEqual(observed.count, 4)
    }

    func testPriorityRequestPromotesPendingSourceAndReusesInFlightSource() {
        let coordinator = RepoRefreshCoordinator(
            queue: DispatchQueue(label: "coordinator-promote-\(UUID().uuidString)"),
            runnerQueue: DispatchQueue.global(qos: .userInitiated)
        )
        let release = DispatchSemaphore(value: 0)
        let firstStarted = expectation(description: "first normal source started")
        let promotedStarted = expectation(description: "promoted source started")
        let promotedCompleted = expectation(description: "promoted source completed")
        let inFlightObserved = expectation(description: "in-flight source observer fired")
        let done = expectation(description: "round finished")
        let order = LockedBox<[String]>([])
        let starts = LockedBox<[String: Int]>([:])

        func recordingJob(_ string: String, blocking: Bool) -> RepoRefreshCoordinator.Job {
            RepoRefreshCoordinator.Job(
                url: URL(string: string)!,
                previousReport: nil,
                run: { _ in
                    starts.update { $0[string, default: 0] += 1 }
                    order.update { $0.append(string) }
                    if blocking {
                        firstStarted.fulfill()
                        release.wait()
                    }
                    return RepoRefreshCoordinatorOutcome(
                        report: RepoRefreshReport(duration: 0.05, succeeded: true),
                        hostUnreachable: false,
                        packagesUpdated: false
                    )
                },
                complete: { _ in },
                skip: {}
            )
        }

        let limits = RepoRefreshScheduler.Limits(stall: 5, kill: 5, total: 30, base: 1, hardMax: 1)
        coordinator.start(
            jobs: [
                recordingJob("https://a.example/", blocking: true),
                recordingJob("https://b.example/", blocking: false),
                recordingJob("https://c.example/", blocking: false)
            ],
            limits: limits,
            onIdle: { _ in done.fulfill() }
        )
        wait(for: [firstStarted], timeout: 5)

        coordinator.submitPriority([
            priorityRequest(
                "https://c.example/",
                onStart: {
                    starts.update { $0["https://c.example/", default: 0] += 1 }
                    order.update { $0.append("https://c.example/") }
                    promotedStarted.fulfill()
                },
                onComplete: { promotedCompleted.fulfill() }
            ),
            priorityRequest(
                "https://a.example/",
                onStart: { XCTFail("in-flight source must not start again") },
                onComplete: { XCTFail("in-flight source must not complete twice") },
                onObserveComplete: { inFlightObserved.fulfill() }
            )
        ], onRejected: { XCTFail("active round must accept priority requests") })

        // The promoted source runs the explicit request in place of the queued
        // normal job and bypasses the single normal slot immediately.
        wait(for: [promotedStarted, promotedCompleted], timeout: 5)
        release.signal()
        wait(for: [inFlightObserved, done], timeout: 5)

        XCTAssertEqual(order.value, ["https://a.example/", "https://c.example/", "https://b.example/"])
        XCTAssertEqual(starts.value["https://c.example/"], 1)
        XCTAssertEqual(starts.value["https://a.example/"], 1)
    }

    func testPriorityRequestStartsWhenConcurrencyAndHostLimitsAreFull() {
        let coordinator = RepoRefreshCoordinator(
            queue: DispatchQueue(label: "coordinator-priority-full-\(UUID().uuidString)"),
            runnerQueue: DispatchQueue.global(qos: .userInitiated)
        )
        let release = DispatchSemaphore(value: 0)
        let normalStarted = expectation(description: "normal sources started")
        normalStarted.expectedFulfillmentCount = 2
        let priorityStarted = expectation(description: "priority source started while limits are full")
        let done = expectation(description: "round finished")
        let normalCount = LockedBox(0)
        let priorityRan = LockedBox(false)

        func blockingJob(_ string: String) -> RepoRefreshCoordinator.Job {
            RepoRefreshCoordinator.Job(
                url: URL(string: string)!,
                previousReport: nil,
                run: { _ in
                    normalCount.update { $0 += 1 }
                    normalStarted.fulfill()
                    release.wait()
                    return RepoRefreshCoordinatorOutcome(
                        report: RepoRefreshReport(duration: 0.05, succeeded: true),
                        hostUnreachable: false,
                        packagesUpdated: false
                    )
                },
                complete: { _ in },
                skip: {}
            )
        }

        // base = 2 and hostLimit = 2: both limits are reached by the two
        // normal sources on the same host.
        let limits = RepoRefreshScheduler.Limits(stall: 5, kill: 5, total: 30, base: 2, hardMax: 2, hostLimit: 2)
        coordinator.start(
            jobs: [
                blockingJob("https://same.example/a/"),
                blockingJob("https://same.example/b/")
            ],
            limits: limits,
            onIdle: { _ in done.fulfill() }
        )
        wait(for: [normalStarted], timeout: 5)
        XCTAssertEqual(normalCount.value, 2)

        coordinator.submitPriority([
            priorityRequest(
                "https://same.example/manual/",
                onStart: {
                    priorityRan.value = true
                    priorityStarted.fulfill()
                }
            )
        ], onRejected: { XCTFail("active round must accept priority requests") })

        wait(for: [priorityStarted], timeout: 5)
        XCTAssertTrue(priorityRan.value)
        release.signal()
        release.signal()
        wait(for: [done], timeout: 5)
    }

    func testPriorityRequestRejectedAfterRoundCompleted() {
        let coordinator = RepoRefreshCoordinator(
            queue: DispatchQueue(label: "coordinator-priority-done-\(UUID().uuidString)"),
            runnerQueue: DispatchQueue.global(qos: .userInitiated)
        )
        let done = expectation(description: "round finished")
        let rejected = expectation(description: "priority request rejected after completion")
        let limits = RepoRefreshScheduler.Limits(stall: 5, kill: 5, total: 30, base: 1, hardMax: 1)
        coordinator.start(
            jobs: [priorityJob("https://a.example/")],
            limits: limits,
            onIdle: { _ in done.fulfill() }
        )
        wait(for: [done], timeout: 5)

        coordinator.submitPriority([
            priorityRequest("https://late.example/", onStart: { XCTFail("completed round must not start jobs") })
        ], onRejected: { rejected.fulfill() })
        wait(for: [rejected], timeout: 5)
    }
}

private final class BlockingFetcher: RepoRefreshDownloading {
    private let lock = NSLock()
    private var count = 0

    var downloadCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func download(
        _ request: URLRequest,
        session: RepoRefreshSession,
        onProgress: ((Double) -> Void)?,
        cancelToken: RepoRefreshCancelToken?
    ) -> RepoDownloadOutcome {
        lock.lock()
        count += 1
        lock.unlock()
        while !session.isCancelled && cancelToken?.isCancelled != true {
            Thread.sleep(forTimeInterval: 0.02)
        }
        return .cancelled
    }
}

private final class LockedBox<Value> {
    private let lock = NSLock()
    private var storage: Value

    init(_ value: Value) {
        self.storage = value
    }

    var value: Value {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            storage = newValue
            lock.unlock()
        }
    }

    func update(_ mutate: (inout Value) -> Void) {
        lock.lock()
        mutate(&storage)
        lock.unlock()
    }
}

// MARK: - A2 download watchdog (real HTTP fixture)

/// Minimal HTTP/1.1 fixture for exercising the real download transport:
/// hangs, stalls after a few bytes, trickles slowly, or starts a response and
/// then delays the rest of the body.
///
/// Note: on this platform URLSession only surfaces a response once enough
/// body bytes have arrived (a 16-byte prefix is buffered, 1 KiB is delivered
/// together with the `didReceive response` callback), so the "response first,
/// body later" scenario sends a 1 KiB prefix with the header.
private final class WatchdogHTTPServer {
    enum Route {
        /// Sends header + `prefix` after `headerDelay`, then `rest` after `bodyDelay`.
        case delayedBody(status: Int = 200, headerDelay: TimeInterval, prefix: Data, bodyDelay: TimeInterval, rest: Data)
        case stallAfterBytes(prefix: Data, contentLength: Int)
        case trickle(chunk: Data, interval: TimeInterval, chunks: Int)
        case hang
    }

    private let listener: NWListener
    private let queue: DispatchQueue
    private let routes: [String: Route]
    private let lock = NSLock()
    private var connections: [NWConnection] = []
    private(set) var port: UInt16 = 0

    static func start(routes: [String: Route]) throws -> WatchdogHTTPServer {
        let server = try WatchdogHTTPServer(routes: routes)
        try server.startListening()
        return server
    }

    private init(routes: [String: Route]) throws {
        self.routes = routes
        self.queue = DispatchQueue(label: "watchdog-fixture-\(UUID().uuidString)")
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        self.listener = try NWListener(using: params)
    }

    private func startListening() throws {
        let ready = DispatchSemaphore(value: 0)
        let failure = LockedBox<String?>(nil)
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                ready.signal()
            case .failed(let error):
                failure.value = "\(error)"
                ready.signal()
            case .cancelled:
                ready.signal()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success, let port = listener.port else {
            throw NSError(domain: "WatchdogHTTPServer", code: 1, userInfo: [NSLocalizedDescriptionKey: failure.value ?? "listener not ready"])
        }
        self.port = port.rawValue
    }

    func cancel() {
        listener.cancel()
        lock.lock()
        let current = connections
        connections.removeAll()
        lock.unlock()
        current.forEach { $0.cancel() }
    }

    private func accept(_ connection: NWConnection) {
        lock.lock()
        connections.append(connection)
        lock.unlock()
        connection.start(queue: queue)
        receiveRequest(connection: connection, buffer: Data())
    }

    private func receiveRequest(connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            var buffer = buffer
            if let data = data {
                buffer.append(data)
            }
            if let range = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<range.lowerBound], as: UTF8.self)
                let path = Self.path(fromRequestHead: head)
                let route = self.routes[path] ?? .delayedBody(status: 404, headerDelay: 0, prefix: Data(), bodyDelay: 0, rest: Data())
                self.serve(route, on: connection)
            } else if error != nil || isComplete {
                connection.cancel()
            } else {
                self.receiveRequest(connection: connection, buffer: buffer)
            }
        }
    }

    private static func path(fromRequestHead head: String) -> String {
        guard let line = head.components(separatedBy: "\r\n").first else { return "/" }
        let parts = line.components(separatedBy: " ")
        return parts.count >= 2 ? parts[1] : "/"
    }

    private func serve(_ route: Route, on connection: NWConnection) {
        switch route {
        case .hang:
            break
        case .delayedBody(let status, let headerDelay, let prefix, let bodyDelay, let rest):
            let header = Data("HTTP/1.1 \(status) OK\r\nContent-Length: \(prefix.count + rest.count)\r\nConnection: close\r\n\r\n".utf8)
            queue.asyncAfter(deadline: .now() + headerDelay) { [weak self] in
                connection.send(content: header + prefix, completion: .contentProcessed { [weak self] _ in
                    guard let self = self, bodyDelay > 0 else {
                        connection.cancel()
                        return
                    }
                    self.queue.asyncAfter(deadline: .now() + bodyDelay) {
                        connection.send(content: rest, completion: .contentProcessed { _ in connection.cancel() })
                    }
                })
            }
        case .stallAfterBytes(let prefix, let contentLength):
            let header = Data("HTTP/1.1 200 OK\r\nContent-Length: \(contentLength)\r\nConnection: close\r\n\r\n".utf8)
            connection.send(content: header + prefix, completion: .contentProcessed { _ in })
        case .trickle(let chunk, let interval, let chunks):
            let header = Data("HTTP/1.1 200 OK\r\nContent-Length: \(chunk.count * chunks)\r\nConnection: close\r\n\r\n".utf8)
            connection.send(content: header, completion: .contentProcessed { _ in })
            sendTrickle(connection: connection, chunk: chunk, interval: interval, remaining: chunks)
        }
    }

    private func sendTrickle(connection: NWConnection, chunk: Data, interval: TimeInterval, remaining: Int) {
        guard remaining > 0 else {
            connection.cancel()
            return
        }
        queue.asyncAfter(deadline: .now() + interval) { [weak self] in
            connection.send(content: chunk, completion: .contentProcessed { [weak self] _ in
                self?.sendTrickle(connection: connection, chunk: chunk, interval: interval, remaining: remaining - 1)
            })
        }
    }
}

final class RepoRefreshWatchdogTests: XCTestCase {
    private func runWatched(
        url: URL,
        session: RepoRefreshSession,
        request: URLRequest,
        limits: RepoRefreshScheduler.Limits,
        deadline: TimeInterval
    ) -> (outcome: RepoDownloadOutcome, killed: Bool) {
        let outcomeBox = LockedBox<RepoDownloadOutcome?>(nil)
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            outcomeBox.value = RepoRequestFetcher().download(request, session: session, onProgress: nil, cancelToken: nil)
            done.signal()
        }
        var killed = false
        let end = Date().addingTimeInterval(deadline)
        while outcomeBox.value == nil && Date() < end {
            let decision = RepoRefreshScheduler.decide(inFlight: [session.flight], now: Date(), limits: limits)
            if decision.kill.contains(url), !killed {
                killed = true
                session.cancel()
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        _ = done.wait(timeout: .now() + 3)
        return (outcomeBox.value ?? .cancelled, killed)
    }

    func testHangAndStallAreCancelledWhileTrickleCompletes() throws {
        let chunk = Data(repeating: 0x41, count: 4096)
        let server = try WatchdogHTTPServer.start(routes: [
            "/hang": .hang,
            "/stall": .stallAfterBytes(prefix: Data(repeating: 0x42, count: 100), contentLength: 5000),
            "/trickle": .trickle(chunk: chunk, interval: 0.2, chunks: 20)
        ])
        defer { server.cancel() }
        let paths = ["hang", "stall", "trickle"]
        let urls = Dictionary(uniqueKeysWithValues: paths.map {
            ($0, URL(string: "http://127.0.0.1:\(server.port)/\($0)")!)
        })
        let sessions = Dictionary(uniqueKeysWithValues: paths.map { ($0, RepoRefreshSession(url: urls[$0]!)) })
        let outcomes = LockedBox<[String: RepoDownloadOutcome]>([:])
        let group = DispatchGroup()
        for path in paths {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let request = URLRequest(url: urls[path]!, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 30)
                let outcome = RepoRequestFetcher().download(
                    request,
                    session: sessions[path]!,
                    onProgress: nil,
                    cancelToken: nil
                )
                outcomes.update { $0[path] = outcome }
                group.leave()
            }
        }

        let limits = RepoRefreshScheduler.Limits(stall: 1.2, kill: 2.2, total: 10, base: 3, hardMax: 3)
        var killed = Set<String>()
        let end = Date().addingTimeInterval(15)
        while outcomes.value.count < paths.count && Date() < end {
            let now = Date()
            for path in paths where outcomes.value[path] == nil {
                let decision = RepoRefreshScheduler.decide(inFlight: [sessions[path]!.flight], now: now, limits: limits)
                if decision.kill.contains(urls[path]!), !killed.contains(path) {
                    killed.insert(path)
                    sessions[path]!.cancel()
                }
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        _ = group.wait(timeout: .now() + 10)

        XCTAssertEqual(killed, ["hang", "stall"])
        guard case .cancelled? = outcomes.value["hang"] else {
            XCTFail("hung request must be cancelled")
            return
        }
        guard case .cancelled? = outcomes.value["stall"] else {
            XCTFail("stalled request must be cancelled")
            return
        }
        XCTAssertEqual(RepoRefreshFailurePolicy.category(for: .stalled, http522Treatment: .timeout), .timeout)

        guard case .completed(let status, let fileURL)? = outcomes.value["trickle"] else {
            XCTFail("slow steady download must complete")
            return
        }
        XCTAssertEqual(status, 200)
        XCTAssertEqual(try Data(contentsOf: fileURL).count, chunk.count * 20)
    }

    func testResponseArrivalCountsAsActivityWhileBodyIsStillPending() throws {
        // The fixture answers at 1.0s (header + 1 KiB of the body) and pauses the
        // rest of the body for 2.0s. With kill = 2.5s, the request can only
        // survive until the body lands at 3.0s if the response counts as
        // activity and moves the kill deadline out from t=2.5s to t=3.5s.
        let prefix = Data(repeating: 0x43, count: 1024)
        let rest = Data(repeating: 0x44, count: 1024)
        let server = try WatchdogHTTPServer.start(routes: [
            "/delayed": .delayedBody(headerDelay: 1.0, prefix: prefix, bodyDelay: 2.0, rest: rest)
        ])
        defer { server.cancel() }
        let url = URL(string: "http://127.0.0.1:\(server.port)/delayed")!
        let session = RepoRefreshSession(url: url)
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 30)
        let limits = RepoRefreshScheduler.Limits(stall: 1.5, kill: 2.5, total: 10, base: 1, hardMax: 1)
        let result = runWatched(url: url, session: session, request: request, limits: limits, deadline: 10)
        XCTAssertFalse(result.killed, "the response must count as activity while the body is still pending")
        guard case .completed(let status, let fileURL) = result.outcome else {
            XCTFail("expected completed download, got \(result.outcome)")
            return
        }
        XCTAssertEqual(status, 200)
        XCTAssertEqual(try Data(contentsOf: fileURL), prefix + rest)
    }

    func testConfiguredRequestTimeoutCapsHangingDownload() throws {
        let server = try WatchdogHTTPServer.start(routes: ["/hang": .hang])
        defer { server.cancel() }
        let url = URL(string: "http://127.0.0.1:\(server.port)/hang")!
        let session = RepoRefreshSession(url: url)
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 0.8)
        let outcomeBox = LockedBox<RepoDownloadOutcome?>(nil)
        let done = expectation(description: "request timed out")
        let started = Date()
        DispatchQueue.global(qos: .userInitiated).async {
            outcomeBox.value = RepoRequestFetcher().download(request, session: session, onProgress: nil, cancelToken: nil)
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        guard case .failed(let status, let error)? = outcomeBox.value else {
            XCTFail("expected a timeout failure")
            return
        }
        XCTAssertEqual(status, 0)
        XCTAssertEqual((error as? URLError)?.code, .timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(started), 4, "the per-request timeout must be the configured one, not the 30s default")
    }
}

final class RepoRefreshTransportTests: XCTestCase {
    func testSessionPoolReusesSessionsByRequestTimeout() {
        let client = RepoRefreshHTTPClient()
        let first = client.session(for: 20)
        let second = client.session(for: 20)
        XCTAssertTrue(first === second, "downloads with the same timeout must share one session")
        XCTAssertEqual(first.configuration.httpMaximumConnectionsPerHost, 3)
        XCTAssertNil(first.configuration.urlCache)
        XCTAssertEqual(first.configuration.timeoutIntervalForRequest, 20, accuracy: 0.001)

        let short = client.session(for: 5)
        XCTAssertFalse(first === short, "a different timeout must use a different session")
        XCTAssertEqual(short.configuration.timeoutIntervalForRequest, 5, accuracy: 0.001)
        XCTAssertEqual(short.configuration.httpMaximumConnectionsPerHost, 3)
        XCTAssertNil(short.configuration.urlCache)
    }
}

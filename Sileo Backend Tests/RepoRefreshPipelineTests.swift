//
//  RepoRefreshPipelineTests.swift
//  Sileo Backend Tests
//

import XCTest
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
            onIdle: { done.fulfill() }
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
}

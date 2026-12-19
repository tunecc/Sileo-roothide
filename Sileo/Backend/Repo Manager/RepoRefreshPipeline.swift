//
//  RepoRefreshPipeline.swift
//  Sileo
//
//  One source's refresh as an injectable pipeline: Release and the preferred
//  index are fetched together, stale or uncompilable index candidates are
//  probed in parallel (Release-listed suffixes first), every constituent of
//  a multi-component catalog is verified against the Release, and CPU-heavy
//  steps keep the scheduler's activity heartbeat alive. The pipeline never
//  mutates a repository directly; file and database effects go through
//  `RepoRefreshPipelineIO`, which keeps the decision logic testable.
//

import Foundation

enum RepoRefreshLogLevel {
    case warning
    case error
}

struct RepoRefreshFailure {
    let category: RepoRefreshFailureCategory
    let statusCode: Int?
    let reason: String
}

struct RepoRefreshPipelineResult {
    let report: RepoRefreshReport
    let failure: RepoRefreshFailure?
    let packagesUpdated: Bool
    let preferredArchitecture: String?
    let rememberedSuffix: String?
    let hostUnreachable: Bool
    let deviceOffline: Bool

    var succeeded: Bool {
        failure == nil
    }
}

struct RepoRefreshPipelineRequest {
    var baseURL: URL
    var isFlat: Bool
    var components: [String]
    var architectures: [String]
    var primaryArchitecture: String
    var foreignArchitectures: [String]
    var extensions: [String]
    var preferredSuffix: String?
    var force: Bool
    var http522Treatment: HTTP522Treatment
    var storedReleaseDate: Date?
    var lastModified: String?
    var initialCandidates: [RepoIndexPathCandidate]? = nil
    /// Per-request timeout cap from "Source Refresh Timeout".
    var requestTimeout: TimeInterval = 20
}

struct RepoRefreshPipelineIO {
    var onReleaseProgress: (Double) -> Void = { _ in }
    var onPackagesProgress: (Double) -> Void = { _ in }
    var setPreferredArchitecture: (String) -> Void = { _ in }
    var hasUnchangedPackages: (RepoReleaseDocument) -> Bool = { _ in false }
    var cachedHashMatches: (String, String, String) -> Bool = { _, _, _ in false }
    var decompress: (URL, String) throws -> URL = { url, _ in url }
    var commitPackages: ([URL], String, String?, String?) throws -> Bool = { _, _, _, _ in false }
    var storeRelease: (URL) -> Void = { _ in }
    var touchPackagesCache: () -> Void = {}
    var log: (String, RepoRefreshLogLevel) -> Void = { _, _ in }
}

final class RepoRefreshPipeline {
    private let fetcher: RepoRefreshDownloading

    init(fetcher: RepoRefreshDownloading = RepoRequestFetcher()) {
        self.fetcher = fetcher
    }

    func refresh(
        request: RepoRefreshPipelineRequest,
        session: RepoRefreshSession,
        io: RepoRefreshPipelineIO
    ) -> RepoRefreshPipelineResult {
        RepoRefreshOperation(request: request, io: io, session: session, fetcher: fetcher).run()
    }
}

// MARK: - Operation

private enum RepoRefreshDownloadResult {
    case file(URL, status: Int)
    case notModified
    case failed(kind: RepoDownloadResultKind, error: Error?)
    case cancelled

    var kind: RepoDownloadResultKind {
        switch self {
        case .file:
            return .data
        case .notModified:
            return .notModified
        case .failed(let kind, _):
            return kind
        case .cancelled:
            return .stalled
        }
    }
}

private struct RepoRefreshVerifiedPart {
    let url: URL
    let fileURL: URL
    let status: Int
    let actualHash: String?
}

private struct RepoRefreshCandidateCheck {
    var parts: [RepoRefreshVerifiedPart] = []
    var differedURLs: [URL] = []
    var unlistedURLs: [URL] = []
    var failures: [(kind: RepoDownloadResultKind, url: URL, error: Error?)] = []
    var statusByURL: [URL: Int] = [:]
    var listedCount = 0
    var notModified = false
    var isCancelled = false

    var isUsable: Bool {
        !isCancelled && failures.isEmpty && differedURLs.isEmpty && unlistedURLs.isEmpty
            && listedCount > 0 && (notModified || !parts.isEmpty)
    }
}

private struct RepoRefreshProbeFailure {
    let kind: RepoDownloadResultKind
    let url: URL
    let error: Error?
}

private enum RepoRefreshCompileOutcome {
    case success(packagesUpdated: Bool)
    case failure(message: String, statusCode: Int, code: RepoRefreshIssue.Code)
    case cancelled
}

private final class RepoRefreshTempFiles {
    private let lock = NSLock()
    private var urls = Set<URL>()

    func register(_ url: URL) {
        lock.lock()
        urls.insert(url)
        lock.unlock()
    }

    func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    func cleanupAll() {
        lock.lock()
        let all = urls
        urls.removeAll()
        lock.unlock()
        for url in all {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

private final class RepoRefreshOperation {
    private struct FetchItem {
        let url: URL
        let lastModified: String?
    }

    private let request: RepoRefreshPipelineRequest
    private let io: RepoRefreshPipelineIO
    private let session: RepoRefreshSession
    private let fetcher: RepoRefreshDownloading
    private let start = Date()
    private let tempFiles = RepoRefreshTempFiles()
    private let repoURLString: String

    private var issues: [RepoRefreshIssue] = []
    private var probeFailures: [RepoRefreshProbeFailure] = []
    private var sawDiffers: (url: URL, statusCode: Int?)?
    private var sawUnlisted: (url: URL, statusCode: Int?)?
    private var contentFailure: (message: String, statusCode: Int, code: RepoRefreshIssue.Code)?
    private var releaseTempFileURL: URL?

    init(
        request: RepoRefreshPipelineRequest,
        io: RepoRefreshPipelineIO,
        session: RepoRefreshSession,
        fetcher: RepoRefreshDownloading
    ) {
        self.request = request
        self.io = io
        self.session = session
        self.fetcher = fetcher
        self.repoURLString = request.baseURL.absoluteString
    }

    func run() -> RepoRefreshPipelineResult {
        defer { tempFiles.cleanupAll() }

        let baseURL = request.baseURL
        let available = request.extensions.isEmpty ? [""] : request.extensions
        let preferredSuffix: String
        if let stored = request.preferredSuffix, available.contains(stored) {
            preferredSuffix = stored
        } else {
            preferredSuffix = available[0]
        }

        let initialCandidates = request.initialCandidates ?? RepoIndexPathResolver.candidateGroups(
            suiteURL: baseURL,
            isFlat: request.isFlat,
            components: request.components,
            release: nil,
            architectures: request.architectures
        )
        let prefetchGroup = initialCandidates.first?.urls ?? []
        let prefetchURLs = prefetchGroup.map {
            RepoIndexPathResolver.fileURL(base: $0, suffix: preferredSuffix)
        }
        let releaseURL = baseURL.appendingPathComponent("Release")

        // Stage 1: Release and the preferred index are requested together.
        enum Stage1Task {
            case release(RepoRefreshDownloadResult)
            case indexes([URL: RepoRefreshDownloadResult])
        }
        let prefetchItems = prefetchURLs.map {
            FetchItem(url: $0, lastModified: prefetchGroup.count == 1 ? request.lastModified : nil)
        }
        let stage1Tasks: [() -> Stage1Task] = [
            {
                let result = self.fetch(url: releaseURL, lastModified: nil) { fraction in
                    self.io.onReleaseProgress(fraction)
                }
                return .release(result)
            },
            {
                let results = self.fetchMany(prefetchItems, onProgress: { fraction in
                    self.io.onPackagesProgress(fraction)
                })
                return .indexes(results)
            }
        ]
        let stage1 = parallelMap(stage1Tasks)
        var releaseResult: RepoRefreshDownloadResult = .cancelled
        var prefetchResults: [URL: RepoRefreshDownloadResult] = [:]
        for task in stage1 {
            switch task {
            case .release(let result):
                releaseResult = result
            case .indexes(let results):
                prefetchResults = results
            }
        }
        if case .file(let file, _) = releaseResult {
            tempFiles.register(file)
        }

        let prefetchKinds = prefetchURLs.map { prefetchResults[$0]?.kind ?? .unreachable(nil) }
        let hostUnreachable: Bool
        let deviceOffline: Bool
        if session.isCancelled {
            hostUnreachable = false
            deviceOffline = false
        } else {
            hostUnreachable = RepoDownloadReachability.hostUnreachable(
                release: releaseResult.kind,
                indexes: prefetchKinds
            )
            deviceOffline = RepoDownloadReachability.deviceOffline(
                release: releaseResult.kind,
                indexes: prefetchKinds
            )
        }

        if session.isCancelled {
            return cancelledFailure(
                "Timed out waiting for Release from \(repoURLString)",
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline
            )
        }

        let releaseFileURL: URL
        switch releaseResult {
        case .cancelled:
            return cancelledFailure(
                "Timed out waiting for Release from \(repoURLString)",
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline
            )
        case .failed(let kind, let error):
            return downloadFailure(
                kind: kind,
                url: releaseURL,
                error: error,
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline,
                preferredArchitecture: nil
            )
        case .notModified:
            let message = "Unexpected not modified response for \(releaseURL)"
            return fail(
                .other,
                statusCode: nil,
                issue: RepoRefreshIssue(code: .other, message: message),
                reason: message,
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline,
                preferredArchitecture: nil
            )
        case .file(let file, _):
            releaseFileURL = file
            releaseTempFileURL = file
        }

        guard let releaseContents = releaseFileURL.aptContents else {
            let message = "Could not parse release file from \(releaseURL)"
            return fail(
                .contentDamaged,
                statusCode: 200,
                issue: RepoRefreshIssue(code: .releaseMalformed, statusCode: 200, message: message),
                reason: message,
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline,
                preferredArchitecture: nil
            )
        }

        let releaseDoc: RepoReleaseDocument
        switch RepoReleaseDocument.parse(releaseContents) {
        case .success(let doc):
            releaseDoc = doc
        case .failure(let error):
            let message = "Could not parse release file from \(releaseURL): \(error)"
            return fail(
                .contentDamaged,
                statusCode: 200,
                issue: RepoRefreshIssue(code: .releaseMalformed, statusCode: 200, message: message),
                reason: message,
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline,
                preferredArchitecture: nil
            )
        }

        guard releaseDoc.fields["components"] != nil else {
            let message = "Could not parse release file from \(releaseURL): missing components"
            return fail(
                .contentDamaged,
                statusCode: 200,
                issue: RepoRefreshIssue(code: .releaseMalformed, statusCode: 200, message: message),
                reason: message,
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline,
                preferredArchitecture: nil
            )
        }

        if let oldDate = request.storedReleaseDate,
           let newDate = releaseDoc.date,
           newDate < oldDate {
            let message = "Release from \(repoURLString) is older than cached Release; keeping cached copy"
            return fail(
                .cdnInconsistent,
                statusCode: 200,
                issue: RepoRefreshIssue(code: .releaseOutdated, statusCode: 200, message: message),
                reason: message,
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline,
                preferredArchitecture: nil
            )
        }

        let releasePreferredArch = releaseDoc.preferredArchitecture(
            primary: request.primaryArchitecture,
            foreign: request.foreignArchitectures
        )
        if let arch = releasePreferredArch {
            io.setPreferredArchitecture(arch)
        }

        let groups = RepoIndexPathResolver.candidateGroups(
            suiteURL: baseURL,
            isFlat: request.isFlat,
            components: request.components,
            release: releaseDoc,
            architectures: request.architectures
        )
        guard let firstGroup = groups.first else {
            let message = "Could not find preferredArch for \(repoURLString)"
            return fail(
                .other,
                statusCode: nil,
                issue: RepoRefreshIssue(code: .packagesMissing, message: message),
                reason: message,
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline,
                preferredArchitecture: releasePreferredArch
            )
        }

        let hashType = releaseDoc.digestFields["sha512"] != nil ? "sha512" : "sha256"

        // Early exit when the Release already lists the cached Packages hash.
        if !request.force && io.hasUnchangedPackages(releaseDoc) {
            io.touchPackagesCache()
            io.onPackagesProgress(1)
            io.onReleaseProgress(1)
            io.storeRelease(releaseFileURL)
            return success(
                packagesUpdated: false,
                preferredArchitecture: releasePreferredArch,
                rememberedSuffix: nil,
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline
            )
        }

        // Stage 2: the preferred index arrived with the Release. It only
        // counts when the Release vouches for that spelling and every
        // downloaded file matches its digest.
        let preferredMatchesFirstGroup = prefetchGroup == firstGroup.urls
        let listedFirstGroup = RepoIndexDigestPolicy.listedSuffixes(
            available,
            bases: firstGroup.urls,
            release: releaseDoc,
            repoBase: baseURL
        )
        let preferredIsUnlisted = !listedFirstGroup.isEmpty && !listedFirstGroup.contains(preferredSuffix)
        var preferredIsStale = false
        var evaluatedFirstGroupSuffixes = Set<String>()

        if preferredMatchesFirstGroup && !preferredIsUnlisted {
            evaluatedFirstGroupSuffixes.insert(preferredSuffix)
            let check = evaluate(
                group: firstGroup.urls,
                suffix: preferredSuffix,
                results: prefetchResults,
                release: releaseDoc
            )
            record(check)
            if check.isCancelled || session.isCancelled {
                return cancelledFailure(
                    "Timed out waiting for Packages from \(repoURLString)",
                    hostUnreachable: hostUnreachable,
                    deviceOffline: deviceOffline
                )
            }
            if !check.differedURLs.isEmpty {
                preferredIsStale = true
            }
            if check.isUsable {
                let outcome = finishCandidate(
                    check: check,
                    group: firstGroup,
                    suffix: preferredSuffix,
                    hashType: hashType,
                    releasePreferredArch: releasePreferredArch,
                    preferredIsStale: preferredIsStale,
                    groupIndex: 0,
                    hostUnreachable: hostUnreachable,
                    deviceOffline: deviceOffline
                )
                if let result = outcome {
                    return result
                }
            }
        }

        // Stage 3: probe the remaining suffixes, listed spellings first, and
        // move to the next architecture only when nothing in this one works.
        if !session.isCancelled && !hostUnreachable && !deviceOffline {
            for (groupIndex, group) in groups.enumerated() {
                if session.isCancelled {
                    break
                }
                let listed = RepoIndexDigestPolicy.listedSuffixes(
                    available,
                    bases: group.urls,
                    release: releaseDoc,
                    repoBase: baseURL
                )
                let batches = RepoIndexDigestPolicy.probeOrder(listed: listed, available: available)
                var evaluatedSuffixes = groupIndex == 0 ? evaluatedFirstGroupSuffixes : Set<String>()
                for batch in batches {
                    let suffixes = batch.filter { !evaluatedSuffixes.contains($0) }
                    guard !suffixes.isEmpty else { continue }
                    var items: [FetchItem] = []
                    for suffix in suffixes {
                        for base in group.urls {
                            items.append(FetchItem(
                                url: RepoIndexPathResolver.fileURL(base: base, suffix: suffix),
                                lastModified: group.urls.count == 1 ? request.lastModified : nil
                            ))
                        }
                    }
                    let results = fetchMany(items, onProgress: { fraction in
                        self.io.onPackagesProgress(fraction)
                    })
                    if session.isCancelled {
                        return cancelledFailure(
                            "Timed out waiting for Packages from \(repoURLString)",
                            hostUnreachable: hostUnreachable,
                            deviceOffline: deviceOffline
                        )
                    }
                    for suffix in suffixes {
                        evaluatedSuffixes.insert(suffix)
                        if session.isCancelled {
                            return cancelledFailure(
                                "Timed out waiting for Packages from \(repoURLString)",
                                hostUnreachable: hostUnreachable,
                                deviceOffline: deviceOffline
                            )
                        }
                        let check = evaluate(
                            group: group.urls,
                            suffix: suffix,
                            results: results,
                            release: releaseDoc
                        )
                        record(check)
                        if check.isCancelled || session.isCancelled {
                            return cancelledFailure(
                                "Timed out waiting for Packages from \(repoURLString)",
                                hostUnreachable: hostUnreachable,
                                deviceOffline: deviceOffline
                            )
                        }
                        if check.isUsable {
                            let outcome = finishCandidate(
                                check: check,
                                group: group,
                                suffix: suffix,
                                hashType: hashType,
                                releasePreferredArch: releasePreferredArch,
                                preferredIsStale: preferredIsStale,
                                groupIndex: groupIndex,
                                hostUnreachable: hostUnreachable,
                                deviceOffline: deviceOffline
                            )
                            if let result = outcome {
                                return result
                            }
                        }
                    }
                }
            }
        }

        if session.isCancelled {
            return cancelledFailure(
                "Timed out waiting for Packages from \(repoURLString)",
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline
            )
        }

        // Nothing produced a catalogue: explain the most trustworthy reason.
        if let contentFailure = contentFailure {
            return fail(
                .contentDamaged,
                statusCode: contentFailure.statusCode,
                issue: RepoRefreshIssue(
                    code: contentFailure.code,
                    statusCode: contentFailure.statusCode,
                    message: contentFailure.message
                ),
                reason: contentFailure.message,
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline,
                preferredArchitecture: releasePreferredArch
            )
        }
        if let differs = sawDiffers {
            let path = RepoIndexPathResolver.relativePath(of: differs.url, repoBase: baseURL)
            let message = "Hash for \(path) from \(repoURLString) is invalid!"
            return fail(
                .cdnInconsistent,
                statusCode: differs.statusCode ?? 200,
                issue: RepoRefreshIssue(
                    code: .digestMismatch,
                    statusCode: differs.statusCode ?? 200,
                    message: message
                ),
                reason: message,
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline,
                preferredArchitecture: releasePreferredArch
            )
        }
        if let unlisted = sawUnlisted {
            let path = RepoIndexPathResolver.relativePath(of: unlisted.url, repoBase: baseURL)
            let message = "Hash for \(path) from \(repoURLString) is invalid!"
            return fail(
                .cdnInconsistent,
                statusCode: unlisted.statusCode ?? 200,
                issue: RepoRefreshIssue(
                    code: .indexUnverified,
                    statusCode: unlisted.statusCode ?? 200,
                    message: message
                ),
                reason: message,
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline,
                preferredArchitecture: releasePreferredArch
            )
        }
        if let failure = selectDownloadFailure() {
            return downloadFailure(
                kind: failure.kind,
                url: failure.url,
                error: failure.error,
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline,
                preferredArchitecture: releasePreferredArch
            )
        }

        let message = "Could not find packages index for \(repoURLString)"
        return fail(
            .other,
            statusCode: nil,
            issue: RepoRefreshIssue(code: .packagesMissing, message: message),
            reason: message,
            hostUnreachable: hostUnreachable,
            deviceOffline: deviceOffline,
            preferredArchitecture: releasePreferredArch
        )
    }

    // MARK: - Candidate completion

    /// Returns nil when the candidate verified but could not be compiled, so
    /// the caller can probe another suffix.
    private func finishCandidate(
        check: RepoRefreshCandidateCheck,
        group: RepoIndexPathCandidate,
        suffix: String,
        hashType: String,
        releasePreferredArch: String?,
        preferredIsStale: Bool,
        groupIndex: Int,
        hostUnreachable: Bool,
        deviceOffline: Bool
    ) -> RepoRefreshPipelineResult? {
        let architecture = group.architecture ?? releasePreferredArch ?? request.primaryArchitecture
        let remembered: String? = (preferredIsStale && groupIndex == 0) ? nil : suffix

        if check.notModified && check.parts.isEmpty {
            io.setPreferredArchitecture(architecture)
            io.touchPackagesCache()
            io.onPackagesProgress(1)
            io.onReleaseProgress(1)
            io.storeRelease(releaseFileURLFromContext())
            return success(
                packagesUpdated: false,
                preferredArchitecture: architecture,
                rememberedSuffix: remembered,
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline
            )
        }

        let singleHash = group.urls.count == 1 ? check.parts.first?.actualHash : nil
        switch compileCandidate(
            parts: check.parts,
            suffix: suffix,
            architecture: architecture,
            singleHash: singleHash,
            hashType: hashType
        ) {
        case .success(let packagesUpdated):
            io.onPackagesProgress(1)
            io.onReleaseProgress(1)
            io.storeRelease(releaseFileURLFromContext())
            return success(
                packagesUpdated: packagesUpdated,
                preferredArchitecture: architecture,
                rememberedSuffix: remembered,
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline
            )
        case .failure(let message, let statusCode, let code):
            contentFailure = (message, statusCode, code)
            io.log(message, .error)
            return nil
        case .cancelled:
            return cancelledFailure(
                "Timed out waiting for Packages from \(repoURLString)",
                hostUnreachable: hostUnreachable,
                deviceOffline: deviceOffline
            )
        }
    }

    private func releaseFileURLFromContext() -> URL {
        releaseTempFileURL ?? request.baseURL.appendingPathComponent("Release")
    }

    // MARK: - Result builders

    private func makeReport(succeeded: Bool, category: RepoRefreshFailureCategory?) -> RepoRefreshReport {
        RepoRefreshReport(
            date: Date(),
            duration: Date().timeIntervalSince(start),
            succeeded: succeeded,
            category: category,
            issues: issues
        )
    }

    private func success(
        packagesUpdated: Bool,
        preferredArchitecture: String?,
        rememberedSuffix: String?,
        hostUnreachable: Bool,
        deviceOffline: Bool
    ) -> RepoRefreshPipelineResult {
        RepoRefreshPipelineResult(
            report: makeReport(succeeded: true, category: nil),
            failure: nil,
            packagesUpdated: packagesUpdated,
            preferredArchitecture: preferredArchitecture,
            rememberedSuffix: rememberedSuffix,
            hostUnreachable: hostUnreachable,
            deviceOffline: deviceOffline
        )
    }

    private func fail(
        _ category: RepoRefreshFailureCategory,
        statusCode: Int?,
        issue: RepoRefreshIssue,
        reason: String,
        hostUnreachable: Bool,
        deviceOffline: Bool,
        preferredArchitecture: String?
    ) -> RepoRefreshPipelineResult {
        issues.append(issue)
        io.log(reason, .error)
        let report = makeReport(succeeded: false, category: category)
        return RepoRefreshPipelineResult(
            report: report,
            failure: RepoRefreshFailure(category: category, statusCode: statusCode, reason: reason),
            packagesUpdated: false,
            preferredArchitecture: preferredArchitecture,
            rememberedSuffix: nil,
            hostUnreachable: hostUnreachable,
            deviceOffline: deviceOffline
        )
    }

    private func cancelledFailure(
        _ message: String,
        hostUnreachable: Bool,
        deviceOffline: Bool
    ) -> RepoRefreshPipelineResult {
        fail(
            .timeout,
            statusCode: nil,
            issue: RepoRefreshIssue(code: .timeout, message: message),
            reason: message,
            hostUnreachable: hostUnreachable,
            deviceOffline: deviceOffline,
            preferredArchitecture: nil
        )
    }

    private func downloadFailure(
        kind: RepoDownloadResultKind,
        url: URL,
        error: Error?,
        hostUnreachable: Bool,
        deviceOffline: Bool,
        preferredArchitecture: String?
    ) -> RepoRefreshPipelineResult {
        let category = RepoRefreshFailurePolicy.category(
            for: kind,
            http522Treatment: request.http522Treatment
        )
        let code = RepoRefreshFailurePolicy.issueCode(
            for: kind,
            http522Treatment: request.http522Treatment
        )
        let status = RepoRefreshFailurePolicy.statusCode(for: kind)
        let detail = error?.localizedDescription ?? ""
        let message: String
        if let status = status {
            message = "\(url) returned status \(status). \(detail)"
        } else {
            message = "Could not fetch \(url): \(detail.isEmpty ? "\(kind)" : detail)"
        }
        return fail(
            category,
            statusCode: status,
            issue: RepoRefreshIssue(code: code, statusCode: status, message: message),
            reason: message,
            hostUnreachable: hostUnreachable,
            deviceOffline: deviceOffline,
            preferredArchitecture: preferredArchitecture
        )
    }

    // MARK: - Downloading

    private func fetch(
        url: URL,
        lastModified: String?,
        onProgress: ((Double) -> Void)? = nil
    ) -> RepoRefreshDownloadResult {
        if session.isCancelled {
            return .cancelled
        }
        var request = URLManager.urlRequest(url)
        request.timeoutInterval = max(1, self.request.requestTimeout)
        if let lastModified = lastModified {
            NSLog("SileoLog: If-Modified-Since: \(lastModified) for \(url)")
            request.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since")
        }
        session.touch()
        let outcome = fetcher.download(
            request,
            session: session,
            onProgress: { [session] fraction in
                session.touch()
                onProgress?(fraction)
            },
            cancelToken: nil
        )
        switch outcome {
        case .cancelled:
            return .cancelled
        case .failed(let status, let error):
            let kind = RepoDownloadClassifier.classify(status: status > 0 ? status : nil, error: error)
            return .failed(kind: kind, error: error)
        case .completed(let status, let fileURL):
            let kind = RepoDownloadClassifier.classify(status: status, error: nil)
            switch kind {
            case .data:
                return .file(fileURL, status: status)
            case .notModified:
                if FileManager.default.fileExists(atPath: fileURL.path) {
                    try? FileManager.default.removeItem(at: fileURL)
                }
                return .notModified
            default:
                if FileManager.default.fileExists(atPath: fileURL.path) {
                    try? FileManager.default.removeItem(at: fileURL)
                }
                return .failed(kind: kind, error: nil)
            }
        }
    }

    private func fetchMany(
        _ items: [FetchItem],
        onProgress: @escaping (Double) -> Void
    ) -> [URL: RepoRefreshDownloadResult] {
        guard !items.isEmpty else { return [:] }
        let lock = NSLock()
        var fractions = [Double](repeating: 0, count: items.count)
        let tasks: [() -> RepoRefreshDownloadResult] = items.enumerated().map { index, item in
            return {
                self.fetch(url: item.url, lastModified: item.lastModified) { fraction in
                    lock.lock()
                    fractions[index] = fraction
                    let total = fractions.reduce(0, +) / Double(items.count)
                    lock.unlock()
                    onProgress(total)
                }
            }
        }
        let results = parallelMap(tasks)
        var dict: [URL: RepoRefreshDownloadResult] = [:]
        for (index, result) in results.enumerated() {
            dict[items[index].url] = result
            if case .file(let file, _) = result {
                tempFiles.register(file)
            }
        }
        return dict
    }

    // MARK: - Verification / compilation

    private func evaluate(
        group: [URL],
        suffix: String,
        results: [URL: RepoRefreshDownloadResult],
        release: RepoReleaseDocument
    ) -> RepoRefreshCandidateCheck {
        var check = RepoRefreshCandidateCheck()
        for base in group {
            let url = RepoIndexPathResolver.fileURL(base: base, suffix: suffix)
            let relativePath = RepoIndexPathResolver.relativePath(of: url, repoBase: request.baseURL)
            let listed = release.hasDigestFields ? release.lists(fileName: relativePath) : true
            guard let result = results[url] else {
                check.failures.append((.unreachable(nil), url, nil))
                continue
            }
            switch result {
            case .cancelled:
                check.isCancelled = true
                return check
            case .failed(let kind, let error):
                check.failures.append((kind, url, error))
                continue
            case .notModified:
                if listed {
                    check.listedCount += 1
                    check.notModified = true
                }
                continue
            case .file(let file, let status):
                check.statusByURL[url] = status
                if !listed {
                    tempFiles.remove(file)
                    check.unlistedURLs.append(url)
                    continue
                }
                check.listedCount += 1
                var hashes: [String: String?] = [:]
                let verification = RepoIndexVerifier.verify(release: release, fileName: relativePath) { key in
                    if let cached = hashes[key] {
                        return cached
                    }
                    let type: HashType = key == "sha512" ? .sha512 : .sha256
                    let value = session.beating {
                        file.hash(ofType: type, cancelled: { self.session.isCancelled })
                    }
                    hashes[key] = value
                    return value
                }
                if session.isCancelled {
                    check.isCancelled = true
                    return check
                }
                switch verification {
                case .verified, .noDigests:
                    let hashKey = release.digestFields["sha512"] != nil ? "sha512" : "sha256"
                    var actualHash: String? = hashes[hashKey] ?? nil
                    if actualHash == nil {
                        let type: HashType = hashKey == "sha512" ? .sha512 : .sha256
                        actualHash = session.beating {
                            file.hash(ofType: type, cancelled: { self.session.isCancelled })
                        }
                    }
                    if session.isCancelled {
                        check.isCancelled = true
                        return check
                    }
                    check.parts.append(RepoRefreshVerifiedPart(
                        url: url,
                        fileURL: file,
                        status: status,
                        actualHash: actualHash
                    ))
                case .differs:
                    tempFiles.remove(file)
                    check.differedURLs.append(url)
                case .unlisted:
                    tempFiles.remove(file)
                    check.unlistedURLs.append(url)
                }
            }
        }
        return check
    }

    private func record(_ check: RepoRefreshCandidateCheck) {
        for failure in check.failures {
            probeFailures.append(RepoRefreshProbeFailure(
                kind: failure.kind,
                url: failure.url,
                error: failure.error
            ))
        }
        if sawDiffers == nil, let url = check.differedURLs.first {
            sawDiffers = (url, check.statusByURL[url])
        }
        if sawUnlisted == nil, let url = check.unlistedURLs.first {
            sawUnlisted = (url, check.statusByURL[url])
        }
    }

    private func compileCandidate(
        parts: [RepoRefreshVerifiedPart],
        suffix: String,
        architecture: String,
        singleHash: String?,
        hashType: String
    ) -> RepoRefreshCompileOutcome {
        if !request.force, let actualHash = singleHash,
           io.cachedHashMatches(suffix, hashType, actualHash) {
            io.setPreferredArchitecture(architecture)
            io.touchPackagesCache()
            NSLog("SileoLog: skipPackages=true")
            return .success(packagesUpdated: false)
        }
        if session.isCancelled {
            return .cancelled
        }
        var decompressed: [URL] = []
        for part in parts {
            do {
                let output = try session.beating {
                    try io.decompress(part.fileURL, suffix)
                }
                if session.isCancelled {
                    tempFiles.register(output)
                    return .cancelled
                }
                if output != part.fileURL {
                    tempFiles.register(output)
                }
                decompressed.append(output)
            } catch {
                let message = "Could not decompress packages from \(repoURLString) (\(suffix)): \(error.localizedDescription)"
                return .failure(message: message, statusCode: part.status, code: .decompressionFailed)
            }
        }
        if !parts.isEmpty {
            io.setPreferredArchitecture(architecture)
        }
        do {
            let updated = try session.beating {
                try io.commitPackages(decompressed, suffix, hashType, singleHash)
            }
            return .success(packagesUpdated: updated)
        } catch {
            let message = "Could not read packages from \(repoURLString) (\(suffix)): \(error.localizedDescription)"
            return .failure(message: message, statusCode: parts.first?.status ?? 0, code: .other)
        }
    }

    // MARK: - Failure selection

    private func failurePriority(_ kind: RepoDownloadResultKind) -> Int {
        switch kind {
        case .deviceOffline:
            return 0
        case .serverError:
            return 1
        case .absent(let status):
            switch status {
            case 401, 403, 451:
                return 2
            case 429:
                return 3
            case 404, 410:
                return 5
            default:
                return 4
            }
        case .stalled:
            return 6
        case .unreachable:
            return 7
        case .data, .notModified:
            return 99
        }
    }

    private func selectDownloadFailure() -> RepoRefreshProbeFailure? {
        guard !probeFailures.isEmpty else { return nil }
        var best = probeFailures[0]
        var bestPriority = failurePriority(best.kind)
        for failure in probeFailures.dropFirst() {
            let priority = failurePriority(failure.kind)
            if priority < bestPriority {
                best = failure
                bestPriority = priority
            }
        }
        return best
    }
}

// MARK: - Helpers

private func parallelMap<T>(_ tasks: [() -> T]) -> [T] {
    guard !tasks.isEmpty else { return [] }
    if tasks.count == 1 {
        return [tasks[0]()]
    }
    let lock = NSLock()
    var results = [T?](repeating: nil, count: tasks.count)
    let group = DispatchGroup()
    let queue = DispatchQueue.global(qos: .userInitiated)
    for (index, task) in tasks.enumerated() {
        group.enter()
        queue.async {
            let value = task()
            lock.lock()
            results[index] = value
            lock.unlock()
            group.leave()
        }
    }
    group.wait()
    return results.map { $0! }
}

//
//  RepoRefreshCore.swift
//  Sileo
//
//  Pure, testable building blocks for the source refresh pipeline:
//  scheduling, download result classification, failure classification,
//  auto-disable policy, Release/index validation and the hash cache store.
//

import Foundation

// MARK: - Selection

enum RepoRefreshSelectionMode {
    case activeOnly
    case activeAndAutoDisabled
    case explicit
}

enum RepoRefreshSelectionPolicy {
    static func includes(disableReason: RepoDisableReason?, mode: RepoRefreshSelectionMode) -> Bool {
        switch mode {
        case .activeOnly:
            return disableReason == nil
        case .activeAndAutoDisabled:
            return disableReason != .manual
        case .explicit:
            return true
        }
    }
}

// MARK: - Scheduling

/// Pure scheduler for the refresh queue. Mirrors the design used by Irisin:
/// sources are judged by activity (not elapsed time), stalled sources give
/// their slot away, and the number of concurrent updates adapts.
enum RepoRefreshScheduler {
    struct Limits: Equatable {
        var stall: TimeInterval = 8
        var kill: TimeInterval = 25
        var total: TimeInterval = 90
        var base: Int = 4
        var hardMax: Int = 12
        var hostLimit: Int = 3

        init(
            stall: TimeInterval = 8,
            kill: TimeInterval = 25,
            total: TimeInterval = 90,
            base: Int = 4,
            hardMax: Int = 12,
            hostLimit: Int = 3
        ) {
            self.stall = stall
            self.kill = kill
            self.total = total
            self.base = max(1, base)
            self.hardMax = max(self.base, hardMax)
            self.hostLimit = max(1, hostLimit)
        }
    }

    struct Flight: Equatable {
        let url: URL
        let started: Date
        let lastActivity: Date
    }

    struct Decision: Equatable {
        var kill: [URL] = []
        var stalled: Set<URL> = []
        var limit: Int
        var heldBack: Bool = false
        var slots: Int = 0
    }

    static func decide(inFlight: [Flight], now: Date, limits: Limits = Limits()) -> Decision {
        var decision = Decision(limit: limits.base)
        var remaining: [Flight] = []
        for flight in inFlight {
            let idle = now.timeIntervalSince(flight.lastActivity)
            let age = now.timeIntervalSince(flight.started)
            if idle >= limits.kill || (idle >= limits.stall && age >= limits.total) {
                decision.kill.append(flight.url)
            } else {
                remaining.append(flight)
                if idle >= limits.stall {
                    decision.stalled.insert(flight.url)
                }
            }
        }
        if !remaining.isEmpty && decision.stalled.count == remaining.count {
            decision.heldBack = true
            decision.limit = limits.base
        } else {
            decision.limit = min(limits.base + decision.stalled.count, limits.hardMax)
        }
        decision.slots = max(0, decision.limit - remaining.count)
        return decision
    }

    static func order(_ pending: [URL], reports: [URL: RepoRefreshReport]) -> [URL] {
        func rank(_ url: URL) -> (Int, TimeInterval) {
            guard let report = reports[url] else { return (1, 0) }
            return (report.failedToFetch ? 2 : 0, report.duration)
        }
        return pending.sorted { lhs, rhs in
            let (left, right) = (rank(lhs), rank(rhs))
            if left != right {
                return left.0 != right.0 ? left.0 < right.0 : left.1 < right.1
            }
            return lhs.absoluteString < rhs.absoluteString
        }
    }
}

// MARK: - Network and host fairness

enum RepoRefreshNetworkKind: Equatable {
    case wifi
    case cellular
    case other
}

enum RepoHostKey {
    /// Groups URLs by endpoint for per-host fairness. Default ports collapse
    /// into the bare host so `https://repo.example/` and
    /// `https://repo.example:443/` share one key.
    static func key(for url: URL) -> String? {
        guard let rawHost = url.host, !rawHost.isEmpty else { return nil }
        let host = rawHost.lowercased()
        guard let port = url.port else { return host }
        let scheme = url.scheme?.lowercased()
        if (scheme == "https" && port == 443) || (scheme == "http" && port == 80) {
            return host
        }
        return "\(host):\(port)"
    }
}

/// Counts in-flight sources per host. Confined to the refresh coordinator's
/// serial queue, so it does not need its own lock.
final class RepoHostFlightGate {
    let limit: Int
    private var inFlight: [String: Int] = [:]

    init(limit: Int) {
        self.limit = max(1, limit)
    }

    func canStart(_ host: String?) -> Bool {
        guard let host = host else { return true }
        return (inFlight[host] ?? 0) < limit
    }

    func start(_ host: String?) {
        guard let host = host else { return }
        inFlight[host, default: 0] += 1
    }

    func finish(_ host: String?) {
        guard let host = host, let count = inFlight[host] else { return }
        if count <= 1 {
            inFlight.removeValue(forKey: host)
        } else {
            inFlight[host] = count - 1
        }
    }
}

// MARK: - Concurrency defaults

/// Default concurrency and scheduling limits for a refresh round. The
/// foreground defaults follow the active network type (Wi-Fi/wired 6,
/// cellular 4, other 4); the adaptive ceiling stays at 12. The user's
/// "Source Refresh Timeout" is applied as the per-request timeout cap, and the
/// scheduler's kill window never closes before that cap.
enum RepoRefreshConcurrency {
    static let defaultWiFi = 6
    static let defaultCellular = 4
    static let defaultOther = 4
    static let defaultBackground = 2
    static let backgroundHardMax = 4
    static let adaptiveHardMax = 12
    static let defaultHostLimit = 3
    static let defaultStall: TimeInterval = 8
    static let defaultKill: TimeInterval = 25
    static let defaultTotal: TimeInterval = 90

    static func foregroundDefault(for network: RepoRefreshNetworkKind) -> Int {
        switch network {
        case .wifi:
            return defaultWiFi
        case .cellular:
            return defaultCellular
        case .other:
            return defaultOther
        }
    }

    static func base(
        isBackground: Bool,
        override: Int,
        network: RepoRefreshNetworkKind,
        repoCount: Int
    ) -> Int {
        let requested: Int
        if isBackground {
            requested = override > 0 ? min(override, backgroundHardMax) : defaultBackground
        } else if override > 0 {
            requested = override
        } else {
            requested = foregroundDefault(for: network)
        }
        return max(1, min(max(1, repoCount), requested))
    }

    static func hardMax(isBackground: Bool, override: Int, base: Int) -> Int {
        let ceiling: Int
        if isBackground {
            ceiling = backgroundHardMax
        } else if override > 0 {
            ceiling = max(adaptiveHardMax, override)
        } else {
            ceiling = adaptiveHardMax
        }
        return max(base, ceiling)
    }

    static func limits(
        isBackground: Bool,
        override: Int,
        network: RepoRefreshNetworkKind,
        timeoutSeconds: TimeInterval,
        repoCount: Int
    ) -> RepoRefreshScheduler.Limits {
        let base = base(
            isBackground: isBackground,
            override: override,
            network: network,
            repoCount: repoCount
        )
        let hardMax = hardMax(isBackground: isBackground, override: override, base: base)
        let timeout = max(1, timeoutSeconds)
        // The scheduler must not cancel a request that is still inside the
        // configured per-request timeout window.
        let kill = max(defaultKill, timeout)
        let total = max(defaultTotal, timeout * 3)
        return RepoRefreshScheduler.Limits(
            stall: defaultStall,
            kill: kill,
            total: total,
            base: base,
            hardMax: hardMax,
            hostLimit: defaultHostLimit
        )
    }
}

// MARK: - Reports

struct RepoRefreshIssue: Codable, Equatable {
    enum Code: String, Codable, Equatable {
        case deviceOffline
        case timeout
        case unreachable
        case rateLimited
        case permissionDenied
        case notFound
        case clientError
        case serverError
        case releaseMalformed
        case releaseOutdated
        case noArchitecture
        case packagesMissing
        case indexUnverified
        case digestMismatch
        case decompressionFailed
        case other
    }

    let code: Code
    let statusCode: Int?
    let message: String

    init(code: Code, statusCode: Int? = nil, message: String = "") {
        self.code = code
        self.statusCode = statusCode
        self.message = message
    }
}

enum RepoRefreshFailureCategory: String, Codable, Equatable {
    /// HTTP 404 / 410: the address is definitively gone.
    case deterministicAddressFailure
    /// HTTP 401 / 403 / 451: authentication, anti-bot or policy block.
    case permissionBlocked
    /// HTTP 429: rate limited.
    case rateLimited
    /// HTTP 5xx (including a real HTTP 522 treated as a website error).
    case serverError
    /// Timeout / stalled / cancelled refresh.
    case timeout
    /// Connection, DNS or TLS failure.
    case network
    /// The device has no usable network. Never counted against a source.
    case deviceOffline
    /// Release malformed, incompatible architecture, decompression failed.
    case contentDamaged
    /// Release older than cached copy, or Release/index digest mismatch.
    case cdnInconsistent
    case other
}

struct RepoRefreshReport: Codable, Equatable {
    var date: Date
    var duration: TimeInterval
    var succeeded: Bool
    var category: RepoRefreshFailureCategory?
    var issues: [RepoRefreshIssue]

    init(date: Date = Date(), duration: TimeInterval, succeeded: Bool, category: RepoRefreshFailureCategory? = nil, issues: [RepoRefreshIssue] = []) {
        self.date = date
        self.duration = duration
        self.succeeded = succeeded
        self.category = category
        self.issues = issues
    }

    var failedToFetch: Bool {
        issues.contains { issue in
            switch issue.code {
            case .unreachable, .timeout, .serverError, .packagesMissing, .releaseMalformed:
                return true
            default:
                return false
            }
        }
    }
}

// MARK: - Download result classification

enum RepoDownloadResultKind: Equatable {
    case data
    case notModified
    case absent(Int)
    case serverError(Int)
    case unreachable(URLError.Code?)
    case stalled
    case deviceOffline
}

enum RepoDownloadClassifier {
    static func classify(status: Int?, error: Error?) -> RepoDownloadResultKind {
        if let error = error {
            if let urlError = error as? URLError {
                return classifyURLError(urlError.code)
            }
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain {
                return classifyURLError(URLError.Code(rawValue: nsError.code))
            }
            if let status = status, status >= 400 {
                return classifyHTTPStatus(status)
            }
            return .unreachable(nil)
        }
        guard let status = status, status > 0 else {
            return .unreachable(nil)
        }
        return classifyHTTPStatus(status)
    }

    private static func classifyHTTPStatus(_ status: Int) -> RepoDownloadResultKind {
        switch status {
        case 304:
            return .notModified
        case 200...299:
            return .data
        case 400...499:
            return .absent(status)
        case 500...599:
            return .serverError(status)
        default:
            return .serverError(status)
        }
    }

    private static func classifyURLError(_ code: URLError.Code) -> RepoDownloadResultKind {
        switch code {
        case .cancelled, .timedOut:
            return .stalled
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
            return .deviceOffline
        default:
            return .unreachable(code)
        }
    }

    static func isDeviceOffline(_ error: Error?) -> Bool {
        classify(status: nil, error: error) == .deviceOffline
    }
}

// MARK: - Failure classification

enum RepoRefreshFailurePolicy {
    static func category(for result: RepoDownloadResultKind, http522Treatment: HTTP522Treatment) -> RepoRefreshFailureCategory {
        switch result {
        case .data, .notModified:
            return .other
        case .deviceOffline:
            return .deviceOffline
        case .stalled:
            return .timeout
        case .unreachable:
            return .network
        case .absent(let status):
            switch status {
            case 404, 410:
                return .deterministicAddressFailure
            case 401, 403, 451:
                return .permissionBlocked
            case 429:
                return .rateLimited
            default:
                return .other
            }
        case .serverError(let status):
            if status == 522 {
                switch http522Treatment {
                case .timeout:
                    return .timeout
                case .websiteError:
                    return .serverError
                }
            }
            return .serverError
        }
    }

    static func issueCode(for result: RepoDownloadResultKind, http522Treatment: HTTP522Treatment = .timeout) -> RepoRefreshIssue.Code {
        switch result {
        case .data, .notModified:
            return .other
        case .deviceOffline:
            return .deviceOffline
        case .stalled:
            return .timeout
        case .unreachable:
            return .unreachable
        case .absent(let status):
            switch status {
            case 404, 410:
                return .notFound
            case 401, 403, 451:
                return .permissionDenied
            case 429:
                return .rateLimited
            default:
                return .clientError
            }
        case .serverError(let status):
            if status == 522 && http522Treatment == .timeout {
                return .timeout
            }
            return .serverError
        }
    }

    static func statusCode(for result: RepoDownloadResultKind) -> Int? {
        switch result {
        case .absent(let status), .serverError(let status):
            return status
        default:
            return nil
        }
    }

    static func issue(for result: RepoDownloadResultKind, message: String = "", http522Treatment: HTTP522Treatment = .timeout) -> RepoRefreshIssue {
        RepoRefreshIssue(
            code: issueCode(for: result, http522Treatment: http522Treatment),
            statusCode: statusCode(for: result),
            message: message
        )
    }
}

// MARK: - Auto disable policy

enum RepoDisableReason: String, Codable, Equatable {
    case manual
    case autoTimeout
    case autoHTTPError
}

struct RepoRefreshCounters: Equatable {
    var consecutiveTimeoutCount: Int = 0
    var consecutiveHTTPErrorCount: Int = 0
    var lastHTTPStatusCode: Int?

    init(consecutiveTimeoutCount: Int = 0, consecutiveHTTPErrorCount: Int = 0, lastHTTPStatusCode: Int? = nil) {
        self.consecutiveTimeoutCount = consecutiveTimeoutCount
        self.consecutiveHTTPErrorCount = consecutiveHTTPErrorCount
        self.lastHTTPStatusCode = lastHTTPStatusCode
    }
}

struct RepoRefreshCounterSettings: Equatable {
    var timeoutAutoDisableEnabled: Bool
    var timeoutThreshold: Int
    var httpErrorAutoDisableEnabled: Bool
    var httpErrorThreshold: Int
    var http522Treatment: HTTP522Treatment

    static let defaultValue = RepoRefreshCounterSettings(
        timeoutAutoDisableEnabled: false,
        timeoutThreshold: 3,
        httpErrorAutoDisableEnabled: true,
        httpErrorThreshold: 2,
        http522Treatment: .timeout
    )
}

struct RepoRefreshCounterResult: Equatable {
    var counters: RepoRefreshCounters
    /// Suggested auto-disable reason. Callers must preserve a manual disable.
    var autoDisableReason: RepoDisableReason?
    /// False when the failure was not counted (device offline).
    var didRecordFailure: Bool
}

enum RepoRefreshStatePolicy {
    static func applyFailure(
        category: RepoRefreshFailureCategory,
        statusCode: Int?,
        counters: RepoRefreshCounters,
        settings: RepoRefreshCounterSettings,
        roundCongested: Bool = false
    ) -> RepoRefreshCounterResult {
        if category == .deviceOffline {
            // Device offline says nothing about the source: leave every
            // counter and the last status untouched.
            return RepoRefreshCounterResult(counters: counters, autoDisableReason: nil, didRecordFailure: false)
        }

        switch category {
        case .deterministicAddressFailure:
            var next = counters
            next.consecutiveTimeoutCount = 0
            if settings.httpErrorAutoDisableEnabled {
                next.consecutiveHTTPErrorCount += 1
                next.lastHTTPStatusCode = statusCode
                let reached = settings.httpErrorThreshold > 0 && next.consecutiveHTTPErrorCount >= settings.httpErrorThreshold
                return RepoRefreshCounterResult(counters: next, autoDisableReason: reached ? .autoHTTPError : nil, didRecordFailure: true)
            }
            next.consecutiveHTTPErrorCount = 0
            next.lastHTTPStatusCode = nil
            return RepoRefreshCounterResult(counters: next, autoDisableReason: nil, didRecordFailure: true)

        case .timeout:
            if roundCongested {
                // Network-wide congestion: record the failed report, but leave
                // the source's counters untouched so this round neither counts
                // toward nor triggers timeout auto-disable.
                return RepoRefreshCounterResult(counters: counters, autoDisableReason: nil, didRecordFailure: true)
            }
            var next = counters
            next.consecutiveHTTPErrorCount = 0
            next.lastHTTPStatusCode = nil
            if settings.timeoutAutoDisableEnabled {
                next.consecutiveTimeoutCount += 1
                let reached = settings.timeoutThreshold > 0 && next.consecutiveTimeoutCount >= settings.timeoutThreshold
                return RepoRefreshCounterResult(counters: next, autoDisableReason: reached ? .autoTimeout : nil, didRecordFailure: true)
            }
            next.consecutiveTimeoutCount = 0
            return RepoRefreshCounterResult(counters: next, autoDisableReason: nil, didRecordFailure: true)

        case .deviceOffline:
            return RepoRefreshCounterResult(counters: counters, autoDisableReason: nil, didRecordFailure: false)

        // Everything below is a transient failure, a permission/policy block or
        // damaged data. None of them may auto-disable a source.
        case .permissionBlocked, .rateLimited, .serverError, .network, .contentDamaged, .cdnInconsistent, .other:
            var next = counters
            next.consecutiveTimeoutCount = 0
            next.consecutiveHTTPErrorCount = 0
            next.lastHTTPStatusCode = nil
            return RepoRefreshCounterResult(counters: next, autoDisableReason: nil, didRecordFailure: true)
        }
    }

    /// Auto-disable suggestions must never override a manual disable.
    static func resolvedDisableReason(current: RepoDisableReason?, suggested: RepoDisableReason?) -> RepoDisableReason? {
        guard current != .manual else { return current }
        return suggested ?? current
    }
}

// MARK: - Round-level congestion

/// Tally of the sources that actually finished a refresh round. Sources that
/// were skipped (host unreachable earlier in the round) are not counted.
struct RepoRefreshRoundSummary: Equatable {
    var completed: Int = 0
    var succeeded: Int = 0
    var timedOut: Int = 0

    mutating func record(_ report: RepoRefreshReport) {
        completed += 1
        if report.succeeded {
            succeeded += 1
        } else if report.category == .timeout {
            timedOut += 1
        }
    }
}

enum RepoRefreshRoundPolicy {
    /// A round in which most finished sources timed out looks like a
    /// network-wide problem (captive portal, VPN/proxy stall, overloaded
    /// link) rather than individual dead sources: those timeouts must not
    /// count toward any source's own timeout auto-disable.
    static func isCongested(_ summary: RepoRefreshRoundSummary) -> Bool {
        guard summary.completed >= 2 else { return false }
        return summary.timedOut * 2 > summary.completed
    }
}

/// Serialises refresh rounds: only one round may be active at a time, so
/// triggering refresh again while a round is running cannot start a second
/// overlapping round.
final class RepoRefreshRoundGate {
    private let lock = NSLock()
    private var running = false

    var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }

    @discardableResult
    func tryBegin() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if running { return false }
        running = true
        return true
    }

    func end() {
        lock.lock()
        running = false
        lock.unlock()
    }
}

// MARK: - Release / index validation

enum RepoReleaseParseError: Error, Equatable {
    case empty
    case containsNUL
    case malformedLine
    case duplicateDigestField(String)
    case noFields
}

struct RepoReleaseDigestEntry: Equatable {
    let hash: String
    let size: Int?
    let path: String
}

struct RepoReleaseDigestList: Equatable {
    let entries: [RepoReleaseDigestEntry]

    init?(field: String) {
        var parsed: [RepoReleaseDigestEntry] = []
        for rawLine in field.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let components = line.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            guard components.count >= 3 else { continue }
            let hash = components[0]
            let size = Int(components[1])
            let path = components[2]
            guard hash.count >= 32, Self.isHex(hash) else { continue }
            parsed.append(RepoReleaseDigestEntry(hash: hash.lowercased(), size: size, path: path))
        }
        guard !parsed.isEmpty else { return nil }
        self.entries = parsed
    }

    private static func isHex(_ value: String) -> Bool {
        value.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57) ||
            (scalar.value >= 65 && scalar.value <= 70) ||
            (scalar.value >= 97 && scalar.value <= 102)
        }
    }

    static func normalizePath(_ path: String) -> String {
        var normalized = path
        while normalized.hasPrefix("./") {
            normalized.removeFirst(2)
        }
        while normalized.hasPrefix("/") {
            normalized.removeFirst()
        }
        return normalized
    }

    func entry(matching fileName: String) -> RepoReleaseDigestEntry? {
        let normalizedName = Self.normalizePath(fileName)
        return entries.first { entry in
            let path = Self.normalizePath(entry.path)
            return path == normalizedName || normalizedName.hasSuffix("/" + path)
        }
    }
}

struct RepoReleaseDocument: Equatable {
    let fields: [String: String]
    let architectures: [String]
    let date: Date?

    static let digestKeys: Set<String> = ["md5sum", "sha1sum", "sha256", "sha512"]
    static let supportedDigestKeys = ["sha512", "sha256"]

    var digestFields: [String: String] {
        var result: [String: String] = [:]
        for key in Self.supportedDigestKeys {
            if let value = fields[key], !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                result[key] = value
            }
        }
        return result
    }

    var hasDigestFields: Bool {
        !digestFields.isEmpty
    }

    static func parse(_ content: String) -> Result<RepoReleaseDocument, RepoReleaseParseError> {
        guard !content.isEmpty else { return .failure(.empty) }
        if content.unicodeScalars.contains(where: { $0.value == 0 }) {
            return .failure(.containsNUL)
        }
        var fields: [String: String] = [:]
        var currentKey: String?
        let lines = content.components(separatedBy: "\n")
        var sawAnyLine = false
        for rawLine in lines {
            sawAnyLine = true
            var line = rawLine
            if line.hasSuffix("\r") {
                line.removeLast()
            }
            if line.isEmpty {
                currentKey = nil
                continue
            }
            if line.hasPrefix(" ") || line.hasPrefix("\t") {
                guard let key = currentKey else {
                    return .failure(.malformedLine)
                }
                let continuation = line.trimmingCharacters(in: .whitespaces)
                let existing = fields[key] ?? ""
                fields[key] = existing.isEmpty ? continuation : existing + "\n" + continuation
                continue
            }
            guard let colon = line.firstIndex(of: ":") else {
                return .failure(.malformedLine)
            }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            guard !key.isEmpty, key.unicodeScalars.allSatisfy({ scalar in
                CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_"
            }) else {
                return .failure(.malformedLine)
            }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if digestKeys.contains(key), fields[key] != nil {
                return .failure(.duplicateDigestField(key))
            }
            fields[key] = value
            currentKey = key
        }
        guard sawAnyLine, !fields.isEmpty else {
            return .failure(sawAnyLine ? .noFields : .empty)
        }
        let architectures: [String]
        if let raw = fields["architectures"] {
            architectures = raw.components(separatedBy: CharacterSet(charactersIn: " ,\t"))
                .filter { !$0.isEmpty }
        } else if let raw = fields["architecture"] {
            architectures = raw.components(separatedBy: CharacterSet(charactersIn: " ,\t"))
                .filter { !$0.isEmpty }
        } else {
            architectures = []
        }
        let date = fields["date"].flatMap(parseDate(_:))
        return .success(RepoReleaseDocument(fields: fields, architectures: architectures, date: date))
    }

    func preferredArchitecture(primary: String, foreign: [String]) -> String? {
        let foreignSet = Set(foreign)
        if architectures.contains(primary) {
            return primary
        }
        for arch in architectures where foreignSet.contains(arch) {
            return arch
        }
        return nil
    }

    private static func parseDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss 'UTC'",
            "EEE, dd MMM yyyy HH:mm:ss 'GMT'",
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss zzz"
        ]
        for format in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = format
            formatter.isLenient = true
            if let date = formatter.date(from: trimmed) {
                return date
            }
        }
        return nil
    }
}

enum RepoIndexVerification: Equatable {
    case verified
    case noDigests
    case differs
    case unlisted
}

enum RepoIndexVerifier {
    /// Verifies a downloaded index file against the Release digest list.
    /// - Parameters:
    ///   - release: parsed Release document.
    ///   - fileName: path of the index relative to the repository base URL.
    ///   - hashProvider: returns the hex digest for a given digest key ("sha256"/"sha512").
    static func verify(
        release: RepoReleaseDocument,
        fileName: String,
        hashProvider: (String) -> String?
    ) -> RepoIndexVerification {
        let digestFields = release.digestFields
        if digestFields.isEmpty {
            return .noDigests
        }
        var matchedAny = false
        var sawMalformedList = false
        for key in RepoReleaseDocument.supportedDigestKeys {
            guard let field = digestFields[key] else { continue }
            guard let list = RepoReleaseDigestList(field: field) else {
                sawMalformedList = true
                continue
            }
            guard let entry = list.entry(matching: fileName) else {
                continue
            }
            guard let actual = hashProvider(key) else {
                return .differs
            }
            if actual.lowercased() != entry.hash.lowercased() {
                return .differs
            }
            matchedAny = true
        }
        if matchedAny {
            return .verified
        }
        if sawMalformedList {
            return .differs
        }
        return .unlisted
    }
}

enum RepoRefreshCacheCheck {
    /// Whether the cached Packages hash for the repository already matches a
    /// Packages entry in the freshly downloaded Release, meaning the index
    /// does not need to be downloaded again.
    static func hasUnchangedPackages(
        release: RepoReleaseDocument,
        repoURL: URL,
        hashCache: RepoHashCacheStore,
        extensions: [String]
    ) -> Bool {
        let digestFields = release.digestFields
        guard let key = RepoReleaseDocument.supportedDigestKeys.first(where: { digestFields[$0] != nil }),
              let field = digestFields[key] else {
            return false
        }
        guard let list = RepoReleaseDigestList(field: field) else {
            return false
        }
        let hashDict = hashCache.hashDict(hashType: key)
        for entry in list.entries {
            let name = (entry.path as NSString).lastPathComponent
            guard name.hasPrefix("Packages") else { continue }
            let ext = name.contains(".") ? (name as NSString).pathExtension : ""
            guard extensions.contains(ext) else { continue }
            let cacheKey = RepoHashCacheStore.packageKey(repoURL: repoURL, ext: ext)
            guard let cached = hashDict[cacheKey] else { continue }
            if cached.lowercased() == entry.hash.lowercased() {
                return true
            }
        }
        return false
    }
}

// MARK: - Thread-safe hash cache

final class RepoHashCacheStore {
    static let shared = RepoHashCacheStore(
        fileURL: EvanderNetworkingCompat.repoHashCacheURL
    )

    private let lock = NSLock()
    private let fileURL: URL
    private var cache: [String: [String: String]]?
    private var loaded = false

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    static func packageKey(repoURL: URL, ext: String) -> String {
        repoURL.appendingPathComponent("Packages").appendingPathExtension(ext).absoluteString
    }

    private func loadLocked() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: fileURL),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dict = object as? [String: [String: String]] else {
            cache = [:]
            return
        }
        cache = dict
    }

    private func saveLocked() {
        guard let cache = cache else { return }
        guard let data = try? JSONSerialization.data(withJSONObject: cache, options: []) else { return }
        let directory = fileURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try? data.write(to: fileURL, options: .atomic)
    }

    func hashDict(hashType: String) -> [String: String] {
        lock.lock()
        defer { lock.unlock() }
        loadLocked()
        return cache?[hashType] ?? [:]
    }

    func storedHash(hashType: String, repoURL: URL, ext: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        loadLocked()
        return cache?[hashType]?[Self.packageKey(repoURL: repoURL, ext: ext)]
    }

    func store(hash: String, hashType: String, repoURL: URL, ext: String) {
        lock.lock()
        loadLocked()
        var dict = cache ?? [:]
        var hashDict = dict[hashType] ?? [:]
        hashDict[Self.packageKey(repoURL: repoURL, ext: ext)] = hash
        dict[hashType] = hashDict
        cache = dict
        saveLocked()
        lock.unlock()
    }

    func snapshot() -> [String: [String: String]] {
        lock.lock()
        defer { lock.unlock() }
        loadLocked()
        return cache ?? [:]
    }
}

/// Keeps the Evander dependency out of this pure file; RepoManager bridges
/// the cache directory URL into the shared store at startup.
enum EvanderNetworkingCompat {
    static var repoHashCacheURL: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let bundleName = ((Bundle.main.infoDictionary?["CFBundleName"] as? String) ?? "")
            .replacingOccurrences(of: " ", with: "")
        return base.appendingPathComponent(bundleName)
            .appendingPathComponent("RepoHashCache")
            .appendingPathExtension("json")
    }
}

// MARK: - Index path candidates

/// Decides which index directories a distribution repository may serve, in
/// the order they should be tried. Mirrors Irisin: architectures listed by the
/// Release come first, the rest of the device architecture chain is the
/// fallback, and every component of a suite is read as one catalogue.
struct RepoIndexPathCandidate: Equatable {
    /// `nil` for flat repositories, which only have one index directory.
    let architecture: String?
    let urls: [URL]
}

enum RepoIndexPathResolver {
    static func candidateGroups(
        suiteURL: URL,
        isFlat: Bool,
        components: [String],
        release: RepoReleaseDocument?,
        architectures: [String]
    ) -> [RepoIndexPathCandidate] {
        guard !isFlat else {
            return [RepoIndexPathCandidate(architecture: nil, urls: [suiteURL.appendingPathComponent("Packages")])]
        }
        let cleanComponents = components.filter { !$0.isEmpty }
        guard !cleanComponents.isEmpty else {
            return [RepoIndexPathCandidate(architecture: nil, urls: [suiteURL.appendingPathComponent("Packages")])]
        }
        let offered = release?.architectures ?? []
        let named = architectures.filter { offered.contains($0) }
        let chain = named.isEmpty ? architectures : named
        return chain.map { architecture in
            RepoIndexPathCandidate(
                architecture: architecture,
                urls: cleanComponents.map {
                    suiteURL
                        .appendingPathComponent($0)
                        .appendingPathComponent("binary-\(architecture)")
                        .appendingPathComponent("Packages")
                }
            )
        }
    }

    static func candidates(
        suiteURL: URL,
        isFlat: Bool,
        components: [String],
        release: RepoReleaseDocument?,
        architectures: [String]
    ) -> [[URL]] {
        candidateGroups(
            suiteURL: suiteURL,
            isFlat: isFlat,
            components: components,
            release: release,
            architectures: architectures
        ).map(\.urls)
    }

    /// Relative path of `url` under the repository base, matching the paths
    /// listed in a Release. Falls back to the last path component.
    static func relativePath(of url: URL, repoBase: URL) -> String {
        let base = repoBase.absoluteString
        let address = url.absoluteString
        guard address.hasPrefix(base) else {
            return url.lastPathComponent
        }
        var rest = String(address.dropFirst(base.count))
        while rest.hasPrefix("/") {
            rest.removeFirst()
        }
        return rest
    }

    static func fileURL(base: URL, suffix: String) -> URL {
        suffix.isEmpty ? base : base.appendingPathExtension(suffix)
    }
}

extension RepoReleaseDocument {
    /// Whether the Release's digest tables list the given index path
    /// (relative to the Release's directory, with or without `./`).
    func lists(fileName: String) -> Bool {
        for key in Self.supportedDigestKeys {
            guard let field = fields[key], let list = RepoReleaseDigestList(field: field) else {
                continue
            }
            if list.entry(matching: fileName) != nil {
                return true
            }
        }
        return false
    }
}

enum RepoIndexDigestPolicy {
    /// Suffixes among `searchPaths` whose index URL is listed in the Release
    /// for at least one of `bases`, in the given order.
    static func listedSuffixes(
        _ searchPaths: [String],
        bases: [URL],
        release: RepoReleaseDocument?,
        repoBase: URL
    ) -> [String] {
        guard let release, release.hasDigestFields else { return [] }
        return searchPaths.filter { suffix in
            bases.contains { base in
                let url = RepoIndexPathResolver.fileURL(base: base, suffix: suffix)
                let path = RepoIndexPathResolver.relativePath(of: url, repoBase: repoBase)
                return release.lists(fileName: path)
            }
        }
    }

    /// Suffix probes in order: what the Release lists first, then the rest.
    static func probeOrder(listed: [String], available: [String]) -> [[String]] {
        let listedSet = Set(listed)
        let rest = available.filter { !listedSet.contains($0) }
        return [listed, rest].filter { !$0.isEmpty }
    }
}

// MARK: - Host reachability

/// Tracks hosts that gave no answer during one refresh round so the rest of
/// that round leaves them alone.
struct RepoUnreachableHostTracker: Equatable {
    private(set) var hosts: Set<String> = []

    static func key(for url: URL) -> String? {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        return host
    }

    func isUnreachable(_ url: URL) -> Bool {
        guard let key = Self.key(for: url) else { return false }
        return hosts.contains(key)
    }

    mutating func markUnreachable(_ url: URL) {
        guard let key = Self.key(for: url) else { return }
        hosts.insert(key)
    }
}

enum RepoDownloadReachability {
    static func reachedServer(_ kind: RepoDownloadResultKind) -> Bool {
        switch kind {
        case .data, .notModified, .absent, .serverError:
            return true
        case .unreachable, .stalled, .deviceOffline:
            return false
        }
    }

    /// No answer at all from a host, and the device is not simply offline.
    static func hostUnreachable(release: RepoDownloadResultKind?, indexes: [RepoDownloadResultKind]) -> Bool {
        let reached = (release.map(reachedServer) ?? false) || indexes.contains(where: reachedServer)
        let offline = release == .deviceOffline || indexes.contains(.deviceOffline)
        return !reached && !offline
    }

    static func deviceOffline(release: RepoDownloadResultKind?, indexes: [RepoDownloadResultKind]) -> Bool {
        release == .deviceOffline || indexes.contains(.deviceOffline)
    }
}

// MARK: - Disabled source categories

/// How a disabled source is grouped in the disabled-sources screen.
enum RepoDisabledSourceCategory: String, Equatable {
    /// The user disabled it.
    case manual
    /// Auto-disabled because the address is definitively gone (404/410).
    case addressFailure
    /// Auto-disabled after repeated timeouts.
    case timeout
    /// Auto-disabled for any other or legacy reason.
    case other
}

struct RepoDisabledSourcePresentation: Equatable {
    let category: RepoDisabledSourceCategory
    let statusCode: Int?
    let reason: String?
    let date: Date?
}

enum RepoDisabledSourceClassifier {
    struct Input: Equatable {
        var disableReason: RepoDisableReason?
        var lastHTTPStatusCode: Int?
        var lastReport: RepoRefreshReport?
        var disabledAt: Date?
        var lastFailureReason: String? = nil
        var lastRefreshAt: Date? = nil
    }

    static func primaryIssue(for input: Input) -> RepoRefreshIssue? {
        guard let report = input.lastReport else { return nil }
        return report.issues.first
    }

    static func statusCode(for input: Input) -> Int? {
        primaryIssue(for: input)?.statusCode ?? input.lastHTTPStatusCode
    }

    static func category(for input: Input) -> RepoDisabledSourceCategory {
        switch input.disableReason {
        case .manual:
            return .manual
        case .autoTimeout:
            return .timeout
        case .autoHTTPError:
            if input.lastReport?.category == .deterministicAddressFailure {
                return .addressFailure
            }
            if input.lastReport?.category == .timeout {
                return .timeout
            }
            let status = statusCode(for: input)
            if status == 404 || status == 410 {
                return .addressFailure
            }
            return .other
        case .none:
            return .other
        }
    }

    /// Latest failure reason, preferring the structured report and falling
    /// back to legacy state written before reports existed.
    static func reason(for input: Input) -> String? {
        if let issue = primaryIssue(for: input), !issue.message.isEmpty {
            return issue.message
        }
        if let legacy = input.lastFailureReason?.trimmingCharacters(in: .whitespacesAndNewlines),
           !legacy.isEmpty {
            return legacy
        }
        if let status = statusCode(for: input) {
            return "HTTP \(status)"
        }
        return nil
    }

    static func failureDate(for input: Input) -> Date? {
        input.lastRefreshAt ?? input.lastReport?.date ?? input.disabledAt
    }

    static func presentation(for input: Input) -> RepoDisabledSourcePresentation {
        RepoDisabledSourcePresentation(
            category: category(for: input),
            statusCode: statusCode(for: input),
            reason: reason(for: input),
            date: failureDate(for: input)
        )
    }
}

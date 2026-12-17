//
//  RepoRefreshCore.swift
//  Sileo
//
//  Pure, testable building blocks for the source refresh pipeline:
//  scheduling, download result classification, failure classification,
//  auto-disable policy, Release/index validation and the hash cache store.
//

import Foundation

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

        init(stall: TimeInterval = 8, kill: TimeInterval = 25, total: TimeInterval = 90, base: Int = 4, hardMax: Int = 12) {
            self.stall = stall
            self.kill = kill
            self.total = total
            self.base = max(1, base)
            self.hardMax = max(self.base, hardMax)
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
        settings: RepoRefreshCounterSettings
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

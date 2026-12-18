//
//  RepoRefreshStateStore.swift
//  Sileo
//
//  Thread-safe persistence for per-source refresh state. The on-disk format
//  is the same `repo-refresh-state.json` dictionary the app has always used,
//  so existing files (written before reports or remembered suffixes existed)
//  keep loading as-is.
//

import Foundation

struct RepoRefreshState: Codable {
    var disableReason: RepoDisableReason?
    var consecutiveTimeoutCount: Int = 0
    var consecutiveHTTPErrorCount: Int = 0
    var lastHTTPStatusCode: Int?
    var lastRefreshAt: Date?
    var lastSuccessAt: Date?
    var lastFailureReason: String?
    var disabledAt: Date?
    var lastReport: RepoRefreshReport?
    /// Compression suffix of the index that last produced a catalogue.
    var preferredIndexSuffix: String?

    init() {}

    private enum CodingKeys: String, CodingKey {
        case disableReason
        case consecutiveTimeoutCount
        case consecutiveHTTPErrorCount
        case lastHTTPStatusCode
        case lastRefreshAt
        case lastSuccessAt
        case lastFailureReason
        case disabledAt
        case lastReport
        case preferredIndexSuffix
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        disableReason = try container.decodeIfPresent(RepoDisableReason.self, forKey: .disableReason)
        consecutiveTimeoutCount = try container.decodeIfPresent(Int.self, forKey: .consecutiveTimeoutCount) ?? 0
        consecutiveHTTPErrorCount = try container.decodeIfPresent(Int.self, forKey: .consecutiveHTTPErrorCount) ?? 0
        lastHTTPStatusCode = try container.decodeIfPresent(Int.self, forKey: .lastHTTPStatusCode)
        lastRefreshAt = try container.decodeIfPresent(Date.self, forKey: .lastRefreshAt)
        lastSuccessAt = try container.decodeIfPresent(Date.self, forKey: .lastSuccessAt)
        lastFailureReason = try container.decodeIfPresent(String.self, forKey: .lastFailureReason)
        disabledAt = try container.decodeIfPresent(Date.self, forKey: .disabledAt)
        lastReport = try container.decodeIfPresent(RepoRefreshReport.self, forKey: .lastReport)
        preferredIndexSuffix = try container.decodeIfPresent(String.self, forKey: .preferredIndexSuffix)
    }

    var isDisabled: Bool {
        disableReason != nil
    }

    var isAutoDisabled: Bool {
        disableReason == .autoTimeout || disableReason == .autoHTTPError
    }

    var isTimeoutAutoDisabled: Bool {
        disableReason == .autoTimeout
    }

    var isHTTPErrorAutoDisabled: Bool {
        disableReason == .autoHTTPError
    }

    var isManualDisabled: Bool {
        disableReason == .manual
    }
}

final class RepoRefreshStateStore {
    private let lock = NSLock()
    private let fileURL: URL
    private var states: [String: RepoRefreshState] = [:]

    init(fileURL: URL) {
        self.fileURL = fileURL
        loadLocked()
    }

    func load() {
        lock.lock()
        loadLocked()
        lock.unlock()
    }

    private func loadLocked() {
        guard let data = try? Data(contentsOf: fileURL) else {
            states = [:]
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([String: RepoRefreshState].self, from: data) else {
            return
        }
        states = decoded
    }

    private func saveLocked() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(states) else {
            return
        }
        let directory = fileURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try? data.write(to: fileURL, options: .atomic)
    }

    func state(forKey key: String) -> RepoRefreshState {
        lock.lock()
        defer { lock.unlock() }
        return states[key] ?? RepoRefreshState()
    }

    func allStates() -> [String: RepoRefreshState] {
        lock.lock()
        defer { lock.unlock() }
        return states
    }

    @discardableResult
    func update(forKey key: String, mutate: (inout RepoRefreshState) -> Void) -> (previous: RepoRefreshState, next: RepoRefreshState) {
        lock.lock()
        let previous = states[key] ?? RepoRefreshState()
        var next = previous
        mutate(&next)
        states[key] = next
        saveLocked()
        lock.unlock()
        return (previous, next)
    }

    func remove(forKey key: String) {
        lock.lock()
        if states.removeValue(forKey: key) != nil {
            saveLocked()
        }
        lock.unlock()
    }

    func prune(validKeys: Set<String>) {
        lock.lock()
        states = states.filter { validKeys.contains($0.key) }
        saveLocked()
        lock.unlock()
    }
}

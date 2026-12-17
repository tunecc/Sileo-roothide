//
//  RepoManager.swift
//  Sileo
//
//  Created by Kabir Oberai on 11/07/19.
//  Copyright © 2022 Sileo Team. All rights reserved.
//

import UIKit
import Evander

enum RepoRefreshSettings {
    static let timeoutKey = "RepoRefreshTimeoutSeconds"
    static let concurrencyOverrideKey = "RepoRefreshConcurrencyOverride"
    static let timeoutAutoDisableEnabledKey = "RepoTimeoutAutoDisableEnabled"
    static let autoDisableAfterTimeoutsKey = "RepoAutoDisableAfterTimeouts"
    static let httpErrorAutoDisableEnabledKey = "RepoHTTPErrorAutoDisableEnabled"
    static let autoDisableAfterHTTPErrorsKey = "RepoAutoDisableAfterHTTPErrors"
    static let http522TreatmentKey = "RepoHTTP522Treatment"

    static let defaultTimeoutSeconds = 20
    static let defaultConcurrencyOverride = 0
    static let defaultTimeoutAutoDisableEnabled = false
    static let defaultAutoDisableAfterTimeouts = 3
    static let defaultHTTPErrorAutoDisableEnabled = true
    static let defaultAutoDisableAfterHTTPErrors = 2
    static let defaultHTTP522Treatment: HTTP522Treatment = .timeout

    static var timeoutSeconds: TimeInterval {
        let rawValue = UserDefaults.standard.integer(forKey: timeoutKey, fallback: defaultTimeoutSeconds)
        return TimeInterval(max(1, rawValue))
    }

    static var concurrencyOverride: Int {
        let rawValue = UserDefaults.standard.integer(forKey: concurrencyOverrideKey, fallback: defaultConcurrencyOverride)
        return max(0, rawValue)
    }

    static var timeoutAutoDisableEnabled: Bool {
        UserDefaults.standard.bool(forKey: timeoutAutoDisableEnabledKey, fallback: defaultTimeoutAutoDisableEnabled)
    }

    static var autoDisableAfterTimeouts: Int {
        let rawValue = UserDefaults.standard.integer(forKey: autoDisableAfterTimeoutsKey, fallback: defaultAutoDisableAfterTimeouts)
        return max(0, rawValue)
    }

    static var httpErrorAutoDisableEnabled: Bool {
        UserDefaults.standard.bool(forKey: httpErrorAutoDisableEnabledKey, fallback: defaultHTTPErrorAutoDisableEnabled)
    }

    static var autoDisableAfterHTTPErrors: Int {
        let rawValue = UserDefaults.standard.integer(forKey: autoDisableAfterHTTPErrorsKey, fallback: defaultAutoDisableAfterHTTPErrors)
        return max(0, rawValue)
    }

    static var http522Treatment: HTTP522Treatment {
        guard let rawValue = UserDefaults.standard.string(forKey: http522TreatmentKey),
              let treatment = HTTP522Treatment(rawValue: rawValue) else {
            return defaultHTTP522Treatment
        }
        return treatment
    }

    static var counterSettings: RepoRefreshCounterSettings {
        RepoRefreshCounterSettings(
            timeoutAutoDisableEnabled: timeoutAutoDisableEnabled,
            timeoutThreshold: autoDisableAfterTimeouts,
            httpErrorAutoDisableEnabled: httpErrorAutoDisableEnabled,
            httpErrorThreshold: autoDisableAfterHTTPErrors,
            http522Treatment: http522Treatment
        )
    }

    static func setTimeoutSeconds(_ value: Int) {
        UserDefaults.standard.set(max(1, value), forKey: timeoutKey)
        UserDefaults.standard.synchronize()
    }

    static func setConcurrencyOverride(_ value: Int) {
        UserDefaults.standard.set(max(0, value), forKey: concurrencyOverrideKey)
        UserDefaults.standard.synchronize()
    }

    static func setTimeoutAutoDisableEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: timeoutAutoDisableEnabledKey)
        UserDefaults.standard.synchronize()
    }

    static func setAutoDisableAfterTimeouts(_ value: Int) {
        UserDefaults.standard.set(max(0, value), forKey: autoDisableAfterTimeoutsKey)
        UserDefaults.standard.synchronize()
    }

    static func setHTTPErrorAutoDisableEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: httpErrorAutoDisableEnabledKey)
        UserDefaults.standard.synchronize()
    }

    static func setAutoDisableAfterHTTPErrors(_ value: Int) {
        UserDefaults.standard.set(max(0, value), forKey: autoDisableAfterHTTPErrorsKey)
        UserDefaults.standard.synchronize()
    }

    static func setHTTP522Treatment(_ treatment: HTTP522Treatment) {
        UserDefaults.standard.set(treatment.rawValue, forKey: http522TreatmentKey)
        UserDefaults.standard.synchronize()
    }
}

// swiftlint:disable:next type_body_length
final class RepoManager {
    static let repoStateDidChangeNotification = Notification.Name("SileoRepoManagerStateDidChange")

    enum RefreshSelectionMode {
        case activeOnly
        case activeAndAutoDisabled
        case explicit
    }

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

    private enum RepoRefreshOutcome {
        case success(report: RepoRefreshReport)
        case failure(category: RepoRefreshFailureCategory, statusCode: Int?, reason: String?, report: RepoRefreshReport)
    }

    private struct RepoRefreshAttempt {
        let outcome: RepoRefreshOutcome
        let report: RepoRefreshReport
        let packagesUpdated: Bool
    }

    private final class RepoRefreshTracker {
        private let lock = NSLock()
        private let errorOutput = NSMutableAttributedString()
        private var errorsFound = false
        private var reposUpdated = 0

        func log(_ message: String, type: LogType) {
            NSLog("SileoLog: \(type)=\(message)")
            lock.lock()
            errorOutput.append(NSAttributedString(
                string: "\(type): \(message)\n",
                attributes: [.foregroundColor: type.color]))
            lock.unlock()
        }

        func markError() {
            lock.lock()
            errorsFound = true
            lock.unlock()
        }

        func incrementReposUpdated() {
            lock.lock()
            reposUpdated += 1
            lock.unlock()
        }

        func snapshot() -> (errorsFound: Bool, reposUpdated: Int, errorOutput: NSAttributedString) {
            lock.lock()
            defer { lock.unlock() }
            return (errorsFound, reposUpdated, errorOutput.copy() as? NSAttributedString ?? NSAttributedString())
        }
    }
    
    private let NO_PGP = true
    private var hasDuplicateRepo = false
    
    static let progressNotification = Notification.Name("SileoRepoManagerProgress")
    private var repoDatabase = DispatchQueue(label: "org.coolstar.SileoStore.repo-database")

    enum RepoHashType: String, CaseIterable {
        case sha256
        case sha512

        var hashType: HashType {
            switch self {
            case .sha256: return .sha256
            case .sha512: return .sha512
            }
        }
    }

    static let shared = RepoManager()

    private(set) var repoList: [Repo] = []
    private var repoListLock = DispatchSemaphore(value: 1)
    private var refreshStates = [String: RepoRefreshState]()
    private let refreshStateLock = DispatchSemaphore(value: 1)
    
    public func sortedRepoList(repos: [Repo]?=nil) -> [Repo] {
        let repos = repos ?? repoListSnapshot()
        return repos.sorted(by: { obj1, obj2 -> Bool in
            return obj1.repoName.localizedCaseInsensitiveCompare(obj2.repoName) == .orderedAscending
        })
    }

    public func update(_ repo: Repo) {
        repoDatabase.async(flags: .barrier) {
            repo.releaseProgress = 0
            repo.packagesProgress = 0
            repo.releaseGPGProgress = 0
            repo.startedRefresh = false
        }
    }

    public func update(_ repos: [Repo]) {
        repoDatabase.sync(flags: .barrier) {
            for repo in repos {
                repo.releaseProgress = 0
                repo.packagesProgress = 0
                repo.releaseGPGProgress = 0
                repo.startedRefresh = false
            }
        }
    }

    // swiftlint:disable:next force_try
    lazy private var dataDetector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    #if targetEnvironment(simulator) || TARGET_SANDBOX
    private var sourcesURL: URL {
        FileManager.default.documentDirectory.appendingPathComponent("sileo.sources")
    }
    #endif

    private var refreshStateURL: URL {
        FileManager.default.documentDirectory.appendingPathComponent("repo-refresh-state.json")
    }

    init() {
        loadRefreshStates()
        #if targetEnvironment(simulator) || TARGET_SANDBOX
        parseSourcesFile(at: sourcesURL)
        #else
        fixLists()
        let directory = URL(fileURLWithPath: CommandPath.sourcesListD)
        let alternative = URL(fileURLWithPath: CommandPath.alternativeSources)
        for item in (directory.implicitContents + alternative.implicitContents)  {
            if item.pathExtension == "list" {
                parseListFile(at: item)
            } else if item.pathExtension == "sources" {
                self.hasDuplicateRepo = false
                parseSourcesFile(at: item)
                if self.hasDuplicateRepo && item.path.hasSuffix("/etc/apt/sources.list.d/sileo.sources") {
                    self.writeListToFile()
                }
            }
        }
        #endif
        if !UserDefaults.standard.bool(forKey: "Sileo.DefaultRepo") {
            UserDefaults.standard.set(true, forKey: "Sileo.DefaultRepo")
            addRepos(with: [
                URL(string: "https://yourepo.com")!,
                URL(string: "https://havoc.app")!,
                URL(string: "https://repo.chariz.com")!,
            ])
        }
        pruneRefreshStates()
    }
    
    private func normalizeURL(_ url: URL) -> URL? {
        var normalizedStr = url.absoluteString
        if normalizedStr.last != "/" {
            normalizedStr.append("/")
        }
        return URL(string: normalizedStr)
    }

    private func repoListSnapshot() -> [Repo] {
        defer { repoListLock.signal() }
        repoListLock.wait()
        return repoList
    }

    private func loadRefreshStates() {
        guard let data = try? Data(contentsOf: refreshStateURL) else {
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let states = try? decoder.decode([String: RepoRefreshState].self, from: data) else {
            return
        }
        refreshStates = states
    }

    private func saveRefreshStatesLocked() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(refreshStates) else {
            return
        }
        try? data.write(to: refreshStateURL, options: .atomic)
    }

    private func pruneRefreshStates() {
        let validKeys = Set(repoListSnapshot().map { $0.refreshStateKey })
        refreshStateLock.wait()
        refreshStates = Dictionary(uniqueKeysWithValues: refreshStates.filter { validKeys.contains($0.key) })
        saveRefreshStatesLocked()
        refreshStateLock.signal()
    }

    func refreshState(for repo: Repo) -> RepoRefreshState {
        defer { refreshStateLock.signal() }
        refreshStateLock.wait()
        return refreshStates[repo.refreshStateKey] ?? RepoRefreshState()
    }

    private func updateRefreshState(for repo: Repo, mutate: (inout RepoRefreshState) -> Void) -> (RepoRefreshState, RepoRefreshState) {
        refreshStateLock.wait()
        let key = repo.refreshStateKey
        let previousState = refreshStates[key] ?? RepoRefreshState()
        var nextState = previousState
        mutate(&nextState)
        refreshStates[key] = nextState
        saveRefreshStatesLocked()
        refreshStateLock.signal()
        return (previousState, nextState)
    }

    private func clearRefreshState(for repo: Repo) {
        refreshStateLock.wait()
        refreshStates.removeValue(forKey: repo.refreshStateKey)
        saveRefreshStatesLocked()
        refreshStateLock.signal()
    }

    func isRepoDisabled(_ repo: Repo) -> Bool {
        refreshState(for: repo).isDisabled
    }

    func isRepoAutoDisabled(_ repo: Repo) -> Bool {
        refreshState(for: repo).isAutoDisabled
    }

    func isRepoManuallyDisabled(_ repo: Repo) -> Bool {
        refreshState(for: repo).isManualDisabled
    }

    func activeRepoList() -> [Repo] {
        repoListSnapshot().filter { !isRepoDisabled($0) }
    }

    func refreshAllCandidateRepoList() -> [Repo] {
        repoListSnapshot().filter { !isRepoManuallyDisabled($0) }
    }

    func disabledRepoList() -> [Repo] {
        repoListSnapshot().filter { isRepoDisabled($0) }
    }

    func effectiveRefreshConcurrency(isBackground: Bool, repoCount: Int) -> Int {
        let override = RepoRefreshSettings.concurrencyOverride
        if override > 0 {
            return min(repoCount, max(1, override))
        }
        return min(repoCount, ProcessInfo.processInfo.processorCount * 2 * (isBackground ? 1 : 2))
    }

    private func restoreCachedPackagesIfNeeded(for repo: Repo) {
        guard !isRepoDisabled(repo),
              repo.packageDict.isEmpty,
              repo.packagesExist else {
            return
        }
        repo.packageDict = PackageListManager.readPackages(repoContext: repo)
        update(repo)
    }

    private func notifyRepoVisibilityDidChange() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: RepoManager.repoStateDidChangeNotification, object: nil)
            NotificationCenter.default.post(name: SourcesViewController.reloadDataNotification, object: nil)
            NotificationCenter.default.post(name: PackageListManager.reloadNotification, object: nil)
            NotificationCenter.default.post(name: NewsViewController.reloadNotification, object: nil)
            if !DownloadManager.shared.queueRunning {
                DownloadManager.shared.reloadData(recheckPackages: true)
            }
        }
    }

    private func applyDisabledState(to repo: Repo) {
        repo.packageDict = [:]
        repo.releaseProgress = 0
        repo.packagesProgress = 0
        repo.releaseGPGProgress = 0
        repo.startedRefresh = false
        postProgressNotification(repo)
    }

    func disableRepo(_ repo: Repo, reason: RepoDisableReason) {
        let (previousState, nextState) = updateRefreshState(for: repo) { state in
            state.disableReason = reason
            state.disabledAt = Date()
            if reason == .manual {
                state.consecutiveTimeoutCount = 0
                state.consecutiveHTTPErrorCount = 0
                state.lastHTTPStatusCode = nil
            }
        }
        applyDisabledState(to: repo)
        if previousState.disableReason != nextState.disableReason || previousState.isDisabled != nextState.isDisabled {
            notifyRepoVisibilityDidChange()
        }
    }

    func enableRepo(_ repo: Repo) {
        enableRepos([repo])
    }

    func enableRepos(_ repos: [Repo]) {
        var didChangeVisibility = false
        for repo in repos {
            let (previousState, nextState) = updateRefreshState(for: repo) { state in
                state.disableReason = nil
                state.disabledAt = nil
                state.consecutiveTimeoutCount = 0
                state.consecutiveHTTPErrorCount = 0
                state.lastHTTPStatusCode = nil
                state.lastFailureReason = nil
            }
            restoreCachedPackagesIfNeeded(for: repo)
            if previousState.isDisabled != nextState.isDisabled {
                didChangeVisibility = true
            }
        }
        if didChangeVisibility {
            notifyRepoVisibilityDidChange()
        }
    }

    func applyStoredState(to repo: Repo) {
        guard isRepoDisabled(repo) else {
            return
        }
        applyDisabledState(to: repo)
    }

    private func recordRefreshSuccess(for repo: Repo, allowAutoEnable: Bool, report: RepoRefreshReport?) {
        let (previousState, nextState) = updateRefreshState(for: repo) { state in
            state.lastRefreshAt = Date()
            state.lastSuccessAt = state.lastRefreshAt
            state.lastFailureReason = nil
            state.consecutiveTimeoutCount = 0
            state.consecutiveHTTPErrorCount = 0
            state.lastHTTPStatusCode = nil
            if let report = report {
                state.lastReport = report
            }
            if allowAutoEnable && state.isAutoDisabled {
                state.disableReason = nil
                state.disabledAt = nil
            }
        }
        if previousState.isAutoDisabled && !nextState.isDisabled {
            restoreCachedPackagesIfNeeded(for: repo)
            notifyRepoVisibilityDidChange()
        }
    }

    private func clearAutoDisableState(for repo: Repo, reason: RepoDisableReason) -> Bool {
        let (previousState, nextState) = updateRefreshState(for: repo) { state in
            switch reason {
            case .autoTimeout:
                state.consecutiveTimeoutCount = 0
                if state.disableReason == .autoTimeout {
                    state.disableReason = nil
                    state.disabledAt = nil
                    state.lastFailureReason = nil
                }
            case .autoHTTPError:
                state.consecutiveHTTPErrorCount = 0
                state.lastHTTPStatusCode = nil
                if state.disableReason == .autoHTTPError {
                    state.disableReason = nil
                    state.disabledAt = nil
                    state.lastFailureReason = nil
                }
            case .manual:
                break
            }
        }

        if previousState.isDisabled && !nextState.isDisabled {
            restoreCachedPackagesIfNeeded(for: repo)
            return true
        }
        return false
    }

    func updateAutoDisablePreference(for reason: RepoDisableReason, enabled: Bool) {
        guard reason == .autoTimeout || reason == .autoHTTPError else {
            return
        }
        guard !enabled else {
            return
        }

        let repos = repoListSnapshot()
        var didChangeVisibility = false
        for repo in repos {
            if clearAutoDisableState(for: repo, reason: reason) {
                didChangeVisibility = true
            }
        }
        if didChangeVisibility {
            notifyRepoVisibilityDidChange()
        }
    }

    func updateHTTP522Treatment(_ treatment: HTTP522Treatment) {
        guard RepoRefreshSettings.http522Treatment != treatment else {
            return
        }

        RepoRefreshSettings.setHTTP522Treatment(treatment)
        refreshStateLock.wait()
        defer { refreshStateLock.signal() }

        var didUpdate = false
        for key in refreshStates.keys {
            guard var state = refreshStates[key], state.lastHTTPStatusCode == 522 else {
                continue
            }

            switch treatment {
            case .websiteError:
                if state.consecutiveHTTPErrorCount == 0, state.consecutiveTimeoutCount > 0 {
                    state.consecutiveHTTPErrorCount = state.consecutiveTimeoutCount
                }
                if state.disableReason == .autoTimeout {
                    state.disableReason = .autoHTTPError
                }
            case .timeout:
                if state.consecutiveTimeoutCount == 0, state.consecutiveHTTPErrorCount > 0 {
                    state.consecutiveTimeoutCount = state.consecutiveHTTPErrorCount
                }
                if state.disableReason == .autoHTTPError {
                    state.disableReason = .autoTimeout
                }
            }

            refreshStates[key] = state
            didUpdate = true
        }

        if didUpdate {
            saveRefreshStatesLocked()
        }
    }

    private func recordRefreshFailure(
        for repo: Repo,
        category: RepoRefreshFailureCategory,
        statusCode: Int?,
        reason: String?,
        report: RepoRefreshReport?
    ) {
        let settings = RepoRefreshSettings.counterSettings
        let (previousState, nextState) = updateRefreshState(for: repo) { state in
            let counters = RepoRefreshCounters(
                consecutiveTimeoutCount: state.consecutiveTimeoutCount,
                consecutiveHTTPErrorCount: state.consecutiveHTTPErrorCount,
                lastHTTPStatusCode: state.lastHTTPStatusCode
            )
            let result = RepoRefreshStatePolicy.applyFailure(
                category: category,
                statusCode: statusCode,
                counters: counters,
                settings: settings
            )
            if let report = report {
                state.lastReport = report
            }
            guard result.didRecordFailure else {
                // Device offline: leave counters, last refresh time and
                // failure reason untouched so a missing network never
                // degrades a source's health.
                return
            }
            state.lastRefreshAt = Date()
            state.lastFailureReason = reason
            state.consecutiveTimeoutCount = result.counters.consecutiveTimeoutCount
            state.consecutiveHTTPErrorCount = result.counters.consecutiveHTTPErrorCount
            state.lastHTTPStatusCode = result.counters.lastHTTPStatusCode
            if let suggested = result.autoDisableReason {
                let resolved = RepoRefreshStatePolicy.resolvedDisableReason(current: state.disableReason, suggested: suggested)
                if resolved != state.disableReason {
                    if state.disableReason != .manual {
                        state.disabledAt = Date()
                    }
                    state.disableReason = resolved
                }
            }
        }
        if previousState.disableReason != nextState.disableReason && nextState.isAutoDisabled {
            applyDisabledState(to: repo)
            notifyRepoVisibilityDidChange()
        }
    }

    private func finalizeRefresh(for repo: Repo, outcome: RepoRefreshOutcome, selectionMode: RefreshSelectionMode) {
        switch outcome {
        case .success(let report):
            recordRefreshSuccess(for: repo, allowAutoEnable: selectionMode != .activeOnly, report: report)
        case .failure(let category, let statusCode, let reason, let report):
            recordRefreshFailure(for: repo, category: category, statusCode: statusCode, reason: reason, report: report)
        }
    }

    func lastRefreshReport(for repo: Repo) -> RepoRefreshReport? {
        refreshState(for: repo).lastReport
    }

    private func refreshableRepos(from repos: [Repo], selectionMode: RefreshSelectionMode) -> [Repo] {
        switch selectionMode {
        case .activeOnly:
            return repos.filter { !isRepoDisabled($0) }
        case .activeAndAutoDisabled:
            return repos.filter { !isRepoManuallyDisabled($0) }
        case .explicit:
            return repos
        }
    }

    private func isTimeoutError(_ error: Error?) -> Bool {
        if let urlError = error as? URLError {
            return urlError.code == .timedOut
        }
        let nsError = error as NSError?
        return nsError?.domain == NSURLErrorDomain && nsError?.code == URLError.timedOut.rawValue
    }

    @discardableResult func addRepos(with urls: [URL]) -> [Repo] {
        var repos = [Repo]()
        func handleDistRepo(_ url: URL) -> Bool {
            let host = url.host?.lowercased()
            switch host {
            case "apt.bigboss.org", "apt.thebigboss.org", "thebigboss.org", "bigboss.org":
                let bigBoss = Repo()
                bigBoss.rawURL = "http://apt.thebigboss.org/repofiles/cydia/"
                bigBoss.suite = "stable"
                bigBoss.components = ["main"]
                bigBoss.rawEntry = """
                Types: deb
                URIs: http://apt.thebigboss.org/repofiles/cydia/
                Suites: stable
                Components: main
                """
                bigBoss.entryFile = "\(CommandPath.sourcesListD)/sileo.sources"
                repoList.append(bigBoss)
                repos.append(bigBoss)
                return true
            case "apt.procurs.us":
                let arch = DpkgWrapper.architecture
                let suite = arch.primary == .rootful ? "iphoneos-arm64/":""
                let jailbreakRepo = Repo()
                jailbreakRepo.rawURL = "https://apt.procurs.us/"
                jailbreakRepo.suite = "\(suite)\(UIDevice.current.cfMajorVersion)"
                jailbreakRepo.components = ["main"]
                jailbreakRepo.rawEntry = """
                Types: deb
                URIs: https://apt.procurs.us/
                Suites: \(suite)\(UIDevice.current.cfMajorVersion)
                Components: main
                """
                jailbreakRepo.entryFile = "\(CommandPath.sourcesListD)/procursus.sources"
                repoList.append(jailbreakRepo)
                repos.append(jailbreakRepo)
                return true
            default: return false
            }
        }

        for url in urls {
            guard let normalizedURL = normalizeURL(url) else {
                continue
            }

            guard shouldAddRepo(normalizedURL) else { continue }
            repoListLock.wait()
            if !handleDistRepo(url) {
                let repo = Repo()
                repo.rawURL = normalizedURL.absoluteString
                repo.suite = "./"
                repo.rawEntry = """
                Types: deb
                URIs: \(repo.repoURL)
                Suites: ./
                Components:
                """
                repo.entryFile = "\(CommandPath.sourcesListD)/sileo.sources"
                repoList.append(repo)
                repos.append(repo)
            }
            repoListLock.signal()
        }
        writeListToFile()
        return repos
    }
    
    private func shouldAddRepo(_ url: URL, _ suite: String="./", _ components: [String]=[]) -> Bool {
        let components = components.filter({$0.isEmpty==false})
        
        guard !hasRepo(with: url, suite: suite, components: components) else { return false }
        #if targetEnvironment(macCatalyst)
        return true
        #else
        if Jailbreak.bootstrap == .procursus {
            guard !(url.host?.localizedCaseInsensitiveContains("apt.bingner.com") ?? false),
                  !(url.host?.localizedCaseInsensitiveContains("test.apt.bingner.com") ?? false),
                  !(url.host?.localizedCaseInsensitiveContains("apt.elucubratus.com") ?? false) else { return false }
        } else {
            guard !(url.host?.localizedCaseInsensitiveContains("apt.procurs.us") ?? false) else { return false }
        }
        return true
        #endif
    }

    public func addDistRepo(url: URL, suites: String, components: String) -> Repo? {
        NSLog("SileoLog: addDistRepo \(url) : \(suites) : \(components)")

        assert((url.host?.count ?? 0) > 0)
        assert(["http","https"].contains(url.scheme?.lowercased()))
        
        var suites = suites.trimmingCharacters(in: .whitespaces)
        if suites.isEmpty { suites = "./" }
        let suitesArray = suites.components(separatedBy: .whitespaces).filter({$0.isEmpty==false})
        guard suitesArray.count <= 1 else {
            return nil
        }
        
        let components = components.trimmingCharacters(in: .whitespaces)
        let componentsArray = components.components(separatedBy: .whitespaces).filter({$0.isEmpty==false})
        guard componentsArray.count <= 1 else {
            return nil
        }
        
        NSLog("SileoLog: \(suites=="./") || \(componentsArray.isEmpty)")
        guard ((suites=="./" ? 1:0) ^ (componentsArray.isEmpty ? 1:0)) == 0 else {
            return nil
        }
        
        guard let normalizedURL = normalizeURL(url) else {
            return nil
        }
        
        guard shouldAddRepo(normalizedURL, suites, componentsArray) else { return nil }

        repoListLock.wait()
        let repo = Repo()
        repo.rawURL = normalizedURL.absoluteString
        repo.suite = suites
        repo.components = componentsArray
        repo.rawEntry = """
        Types: deb
        URIs: \(repo.rawURL)
        Suites: \(suites)
        Components: \(components)
        """
        repo.entryFile = "\(CommandPath.sourcesListD)/sileo.sources"
        repoList.append(repo)
        repoListLock.signal()
        writeListToFile()
        return repo
    }

    @discardableResult func addRepo(with url: URL) -> [Repo] {
        addRepos(with: [url])
    }

    func remove(repos: [Repo]) {
        repoListLock.wait()
        repoList.removeAll { repos.contains($0) }
        repoListLock.signal()
        writeListToFile()
        for repo in repos {
            clearRefreshState(for: repo)
            UserDefaults.standard.removeObject(forKey: "preferredArch_\(repo.url!)")
            UserDefaults.standard.synchronize()
            DatabaseManager.shared.deleteRepo(repo: repo)
            PaymentManager.shared.removeProviders(for: repo)
            DependencyResolverAccelerator.shared.removeRepo(repo: repo)
        }
        DownloadManager.shared.reloadData(recheckPackages: true)
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: RepoManager.repoStateDidChangeNotification, object: nil)
        }
        NotificationCenter.default.post(name: NewsViewController.reloadNotification, object: nil)
    }

    func remove(repo: Repo) {
        remove(repos: [repo])
    }

    func repo(with repo: Repo) -> Repo? {
        let url = URL(string: repo.rawURL)!
        return self.repo(with: url, suite: repo.suite, components: repo.components)
    }
    
    func repo(with url: URL, suite: String="./", components: [String]?=[]) -> Repo? {
        let components = components?.filter({$0.isEmpty==false}) ?? []
        let url = normalizeURL(url)!
        defer { repoListLock.signal() }
        repoListLock.wait()
        
        // apt doesn't like having different url schemes for the same repo
        var urlcomponents = URLComponents(string: url.absoluteString)!
        urlcomponents.scheme = "url"
        
        for repo in repoList {
            var repourlcomponents = URLComponents(string: repo.rawURL)!
            repourlcomponents.scheme = "url"
            
            if urlcomponents == repourlcomponents && repo.suite==suite && Set(repo.components)==Set(components) {
                return repo
            }
        }
        return nil
    }

    func repo(withSourceFile sourceFile: String, packagesFile: URL? = nil) -> Repo? {
        let matches = repoListSnapshot().filter { $0.rawEntry == sourceFile }
        guard matches.count > 1, let packagesFile = packagesFile else { return matches.first }
        // Multiple suites or URIs can share the same deb822 stanza.
        return matches.first { $0.archAvailabile && cacheFile(named: "Packages", for: $0) == packagesFile }
    }

    func hasRepo(with url: URL, suite: String="./", components: [String]?=[]) -> Bool {
        return repo(with: url, suite: suite, components: components) != nil
    }

    private func parseRepoEntry(_ repoEntry: String, at url: URL, withTypes types: [String], uris: [String], suites: [String], components: [String]?) {
        let components = components?.filter({$0.isEmpty==false}) ?? []
        
        guard types.contains("deb") else {
            return
        }

        for repoURL in uris {
            guard let _repoURL = URL(string: repoURL), ["http","https"].contains(_repoURL.scheme?.lowercased()), _repoURL.host != nil else {
                continue
            }
            
            guard !hasRepo(with: _repoURL, suite: suites[0], components: components) else {
                self.hasDuplicateRepo = true
                continue
            }
            
            let repos = suites.map { (suite: String) -> Repo in
                let repo = Repo()
                repo.rawEntry = repoEntry
                repo.rawURL = {
                    repoURL + (repoURL.last == "/" ? "" : "/")
                }()
                var suite = suite
                if suite.isEmpty {
                    suite = "./"
                }
                repo.suite = suite
                repo.components = components
                repo.entryFile = url.absoluteString
                return repo
            }

            repoListLock.wait()
            repoList += repos
            repoListLock.signal()
        }
    }

    var cachePrefix: URL {
        #if targetEnvironment(simulator) || TARGET_SANDBOX
        let listsURL = FileManager.default.documentDirectory.appendingPathComponent("lists")
        if !listsURL.dirExists {
            try? FileManager.default.createDirectory(at: listsURL, withIntermediateDirectories: true)
        }
        return listsURL
        #else
        return URL(fileURLWithPath: CommandPath.lists)
        #endif
    }

    func cachePrefix(for repo: Repo) -> URL {
        var prefix = repo.repoURL
        prefix = String(prefix.drop(prefix: "https://"))
        prefix = String(prefix.drop(prefix: "http://"))
        if !prefix.hasSuffix("/") {
            prefix += "/"
        }
        if repo.isFlat {
            prefix += repo.suite
        }
        prefix = prefix.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "_", with: "%5f").replacingOccurrences(of: "/", with: "_")
        return cachePrefix.appendingPathComponent(prefix)
    }

    func cacheFile(named name: String, for repo: Repo) -> URL {
        //let arch = DpkgWrapper.architecture.primary.rawValue
        let arch = repo.preferredArch //prevent apt from installing foreign packages
        let prefix = cachePrefix(for: repo)
        if !repo.isFlat && name == "Packages" {
            return prefix
            .deletingLastPathComponent()
                .appendingPathComponent(prefix.lastPathComponent +
                    repo.components.joined(separator: "_") + "_"
                    + "binary-" + arch! + "_"
                    + name)
        }
        return prefix
            .deletingLastPathComponent()
            .appendingPathComponent(prefix.lastPathComponent + name)
    }

    private static let iconQueue = OperationQueue(name: "iconQueue", maxConcurrent: 10)
    private func _checkUpdatesInBackground(_ repos: [Repo]) {
        NSLog("SileoLog: _checkUpdatesInBackground \(repos)")
        defer {
            NSLog("SileoLog: _checkUpdatesInBackground finished")
        }

        let dispatchGroup = DispatchGroup()
        dispatchGroup.notify(queue: .global()) {
            NSLog("SileoLog: _checkUpdatesInBackground background finished")
        }

        for repo in repos {
            
//            NSLog("SileoLog: _checkUpdatesInBackground \(repo.url) \(repo.isLoaded) \(cacheFile(named: "Release", for: repo)) \(cacheFile(named: "Release", for: repo).aptContents)")
            if !repo.isLoaded {
                let releaseFile = cacheFile(named: "Release", for: repo)
                if let info = releaseFile.aptContents,
                    let release = try? ControlFileParser.dictionary(controlFile: info, isReleaseFile: true).0,
                    let repoName = release["label"] ?? release["origin"] {
                    repo.repoName = repoName
//                    NSLog("SileoLog: _checkUpdatesInBackground \(repo.url) \(repo.repoName)")
                    let links = dataDetector.matches(
                        in: repo.repoName, range: NSRange(repoName.startIndex..<repoName.endIndex, in: repoName)
                    )
//                    NSLog("SileoLog: _checkUpdatesInBackground \(repo.url) \(links)")
                    if !links.isEmpty {
                        repo.repoName = ""
                    }

                    repo.repoDescription = release["description"] ?? ""
                    repo.isLoaded = true
                }
            }

            if !repo.isIconLoaded {

                //prevent hundreds of repos drain/block the Global Dispatch Queue
                //DispatchQueue.global().async {
                dispatchGroup.enter()
                RepoManager.iconQueue.addOperation {
                    defer { dispatchGroup.leave() }
                    @discardableResult func image(for url: URL, scale: CGFloat) -> Bool {
                        let cache = EvanderNetworking.imageCache(url, scale: scale)
                        if let image = cache.1 {
                            DispatchQueue.main.async {
                                repo.repoIcon = image
                            }
                            if !cache.0 {
                                repo.isIconLoaded = true
                                return true
                            }
                        }
                        if let iconData = try? Data(contentsOf: url) {
                            DispatchQueue.main.async {
                                repo.repoIcon = UIImage(data: iconData, scale: scale)
                                EvanderNetworking.saveCache(url, data: iconData)
                            }
                            repo.isIconLoaded = true
                            return true
                        }
                        return false
                    }
                    
                    if repo.url?.host == "apt.thebigboss.org" {
                        let url = StoreURL("deprecatedicons/BigBoss@\(Int(UIScreen.main.scale))x.png")!
                        image(for: url, scale: UIScreen.main.scale)
                    } else {
                        let scale = Int(UIScreen.main.scale)
                        var shouldBreak = false
                        for i in (1...scale).reversed() {
                            guard !shouldBreak else { continue }
                            let filename = i == 1 ? CommandPath.RepoIcon : "\(CommandPath.RepoIcon)@\(i)x"
                            if let iconURL = URL(string: repo.repoURL)?
                                .appendingPathComponent(filename)
                                .appendingPathExtension("png") {
                                shouldBreak = image(for: iconURL, scale: CGFloat(scale))
                            }
                        }
                    }
                    
                }
            }
        }
    }

    func checkUpdatesInBackground() {
        _checkUpdatesInBackground(repoList)
    }
    
    func checkUpdatesInBackground(_ repo: Repo) {
        _checkUpdatesInBackground([repo])
    }

    private func fixLists() {
        #if !targetEnvironment(simulator) && !TARGET_SANDBOX
        var directory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: CommandPath.lists, isDirectory: &directory)
        if !exists || !directory.boolValue {
            NSLog("SileoLog: fixLists \(exists) \(directory) \(directory.boolValue)")
            spawnAsRoot(args: [CommandPath.rm, "-rf", rootfs(CommandPath.lists)])
            spawnAsRoot(args: [CommandPath.mkdir, "-p", rootfs(CommandPath.lists)])
            spawnAsRoot(args: [CommandPath.chown, "-R", "root:wheel", rootfs(CommandPath.lists)])
            spawnAsRoot(args: [CommandPath.chmod, "-R", "0755", rootfs(CommandPath.lists)])
        }
        #endif
    }

    @discardableResult
    func queue(
        from url: URL?,
        lastModifiedTime: String? = nil,
        progress: ((EvanderDownloader, DownloadProgress) -> Void)?,
        success: @escaping (EvanderDownloader, Int,  URL) -> Void,
        failure: @escaping (EvanderDownloader?, Int, Error?) -> Void,
        waiting: ((EvanderDownloader, String) -> Void)? = nil
    ) -> EvanderDownloader? {
        NSLog("SileoLog: queue EvanderDownloader \(url)")

        guard let url = url else {
            failure(nil, 520, nil)
            return nil
        }

        var request = URLManager.urlRequest(url)
        if let lastModifiedTime = lastModifiedTime {
            NSLog("SileoLog: If-Modified-Since: \(lastModifiedTime) for \(url)")
            request.setValue(lastModifiedTime, forHTTPHeaderField: "If-Modified-Since")
        }
        guard let task = EvanderDownloader(request: request) else {
            NSLog("SileoLog: EvanderDownloader init failed for \(url)")
            return nil
        }
        task.progressCallback = { task, responseProgress in
            progress?(task, responseProgress)
        }
        task.errorCallback = { task, status, error, url in
            NSLog("SileoLog: errorCallback=\(status) request=\(request) url=\(url) error=\(error)")

            if let url = url {
                try? FileManager.default.removeItem(at: url)
            }
            failure(task, status, error)
        }
        task.didFinishCallback = { task, status, url in
            success(task, status, url)
        }
        task.waitingCallback = { task, message in
            waiting?(task, message)
        }
        task.make()
        return task
    }

    func fetch(
        from url: URL,
        lastModifiedTime: String? = nil,
        withExtensionsUntilSuccess extensions: [String],
        taskupdate: ((EvanderDownloader) -> Void)?,
        progress: ((EvanderDownloader, DownloadProgress) -> Void)?,
        success: @escaping (EvanderDownloader, Int, URL, URL) -> Void,
        failure: @escaping (EvanderDownloader?, Int, Error?) -> Void
    ) {
        guard !extensions.isEmpty else {
            failure(nil, 404, nil)
            return
        }
        let fullURL: URL
        if extensions[0] == "" {
            fullURL = url
        } else {
            fullURL = url.appendingPathExtension(extensions[0])
        }
        let session = queue(
            from: fullURL,
            lastModifiedTime: lastModifiedTime,
            progress: progress,
            success: { task, status, url in
                success(task, status, fullURL, url)
            },
            failure: { task, status, error in
                let newExtensions = Array(extensions.dropFirst())
                guard !newExtensions.isEmpty else { return failure(task, status, error) }
                self.fetch(from: url, lastModifiedTime: lastModifiedTime, withExtensionsUntilSuccess: newExtensions, taskupdate: taskupdate, progress: progress, success: success, failure: failure)
            }
        )
        
        if let session=session {
            taskupdate?(session)
            session.resume()
        } else {
            failure(nil, 520, nil)
        }
    }
    
    private func packagesLastUpdatedTime(_ repo: Repo) -> String? {

        if !repo.packagesExist {
            return nil
        }
        let packagesFile = cacheFile(named: "Packages", for: repo)
        if !packagesFile.exists {
            return nil
        }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: packagesFile.path),
              let modifiedDate = attributes[.modificationDate] as? Date
        else {
            return nil
        }

        let formatter = DateFormatter()
        formatter.timeZone = TimeZone.init(abbreviation: "GMT")
        formatter.dateFormat = "E, d MMM yyyy HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US")

        return "\(formatter.string(from: modifiedDate)) GMT"
    }

    public func postProgressNotification(_ repo: Repo?) {
//        DispatchQueue.main.async {
            NotificationCenter.default.post(name: RepoManager.progressNotification, object: repo)
//        }
    }
    
    enum LogType: CustomStringConvertible {
        case error
        case warning

        var description: String {
            switch self {
            case .error:
                return "Error"
            case .warning:
                return "Warning"
            }
        }

        var color: UIColor {
            switch self {
            case .error:
                return UIColor(red: 219/255, green: 44/255, blue: 56/255, alpha: 1)
            case .warning:
                return UIColor(red: 1, green: 231/255, blue: 146/255, alpha: 1)
            }
        }
    }
    
  
    // swiftlint:disable function_body_length
    private func _update (
        force: Bool,
        forceReload: Bool,
        isBackground: Bool,
        selectionMode: RefreshSelectionMode,
        repos: [Repo],
        completion: @escaping (Bool, NSAttributedString) -> Void
    ) {
        fixLists()

        let tracker = RepoRefreshTracker()

        var backgroundIdentifier: UIBackgroundTaskIdentifier?
        backgroundIdentifier = UIApplication.shared.beginBackgroundTask {
            backgroundIdentifier.map(UIApplication.shared.endBackgroundTask)
            backgroundIdentifier = nil
        }

        let refreshable = self.sortedRepoList(repos: refreshableRepos(from: repos, selectionMode: selectionMode))
        for repo in refreshable {
            repo.startedRefresh = true
            self.postProgressNotification(repo)
        }

        var reposByURL: [URL: Repo] = [:]
        var urls: [URL] = []
        var seenURLs = Set<URL>()
        for repo in refreshable {
            guard let url = repo.url ?? URL(string: repo.repoURL) else { continue }
            reposByURL[url] = repo
            if seenURLs.insert(url).inserted {
                urls.append(url)
            }
        }
        var reports: [URL: RepoRefreshReport] = [:]
        for url in urls {
            if let repo = reposByURL[url], let report = refreshState(for: repo).lastReport {
                reports[url] = report
            }
        }
        let orderedURLs = RepoRefreshScheduler.order(urls, reports: reports)
        var pending: [Repo] = orderedURLs.compactMap { reposByURL[$0] }

        let timeoutSeconds = RepoRefreshSettings.timeoutSeconds
        let baseConcurrency = max(1, effectiveRefreshConcurrency(isBackground: isBackground, repoCount: max(1, pending.count)))
        let limits = RepoRefreshScheduler.Limits(
            stall: min(8, max(2, timeoutSeconds / 2)),
            kill: max(timeoutSeconds, 5),
            total: max(timeoutSeconds * 3, 90),
            base: baseConcurrency,
            hardMax: baseConcurrency + 4
        )

        let schedulerQueue = DispatchQueue(label: "org.coolstar.SileoStore.repo-refresh-scheduler")
        var inFlight: [String: (session: RepoRefreshSession, repo: Repo)] = [:]
        var cancellingCount = 0
        var isFinished = false
        var timer: DispatchSourceTimer?

        func completeOnMain() {
            DispatchQueue.main.async {
                #if !targetEnvironment(macCatalyst)
                var files = self.cachePrefix.implicitContents
                var expectedFiles: [String] = []
                expectedFiles = self.repoList.flatMap { (repo: Repo) -> [String] in
                    var names = [
                        "Release",
                        "Release.gpg"
                    ]
                    if repo.packagesExist {
                        names.append("Packages")
                    }
                    #if ENABLECACHINGBETA
                    names.append("Packages.plist")
                    #endif

                    // dismiss progress bar for any repo (also broken repos)
                    repo.releaseProgress = 0
                    repo.packagesProgress = 0
                    repo.releaseGPGProgress = 0
                    repo.startedRefresh = false

                    return names.map {
                        self.cacheFile(named: $0, for: repo).lastPathComponent
                    }
                }
                expectedFiles.append("lock")
                expectedFiles.append("partial")

                files.removeAll { expectedFiles.contains($0.lastPathComponent) }
                files.forEach(deleteFileAsRoot)
                #endif

                // dismiss progress bar for broken repos
                self.postProgressNotification(nil)

                let snapshot = tracker.snapshot()
                NSLog("SileoLog: reposUpdated=\(snapshot.reposUpdated)")
                if snapshot.reposUpdated > 0 {
                    DownloadManager.aptQueue.async {
                        DatabaseManager.shared.saveQueue()
                        DownloadManager.shared.repoRefresh()
                        DispatchQueue.global().async {
                            DependencyResolverAccelerator.shared.preflightInstalled()
                            CanisterResolver.shared.queueCache()
                        }
                    }
                }

                DispatchQueue.main.async {
                    if snapshot.reposUpdated > 0 {
                        NotificationCenter.default.post(name: PackageListManager.reloadNotification, object: nil)
                        NotificationCenter.default.post(name: NewsViewController.reloadNotification, object: nil)
                    }
                    completion(snapshot.errorsFound, snapshot.errorOutput)

                    // This method can be safely called on a non-main thread.
                    backgroundIdentifier.map(UIApplication.shared.endBackgroundTask)
                }
            }
        }

        func checkFinished() {
            guard !isFinished, pending.isEmpty, inFlight.isEmpty, cancellingCount == 0 else { return }
            isFinished = true
            timer?.cancel()
            timer = nil
            completeOnMain()
        }

        func pump() {
            guard !isFinished else { return }
            let now = Date()
            let decision = RepoRefreshScheduler.decide(
                inFlight: inFlight.values.map { $0.session.flight },
                now: now,
                limits: limits
            )
            if !decision.kill.isEmpty {
                let killedURLs = Set(decision.kill)
                let killedIDs = inFlight.compactMap { id, entry in
                    killedURLs.contains(entry.session.url) ? id : nil
                }
                for id in killedIDs {
                    if let entry = inFlight.removeValue(forKey: id) {
                        entry.session.cancel()
                        cancellingCount += 1
                    }
                }
            }
            let currentDecision = RepoRefreshScheduler.decide(
                inFlight: inFlight.values.map { $0.session.flight },
                now: now,
                limits: limits
            )
            var slots = currentDecision.slots
            while slots > 0 && !pending.isEmpty {
                let repo = pending.removeFirst()
                guard let url = repo.url ?? URL(string: repo.repoURL) else {
                    tracker.log("Invalid repository URL for \(repo.rawURL)", type: .error)
                    tracker.markError()
                    self.finalizeRefresh(
                        for: repo,
                        outcome: .failure(
                            category: .other,
                            statusCode: nil,
                            reason: "Invalid repository URL for \(repo.rawURL)",
                            report: RepoRefreshReport(duration: 0, succeeded: false, category: .other)
                        ),
                        selectionMode: selectionMode
                    )
                    continue
                }
                let session = RepoRefreshSession(url: url)
                let sessionID = session.id
                inFlight[sessionID] = (session, repo)
                slots -= 1
                DispatchQueue.global(qos: .userInitiated).async {
                    let attempt = self.refreshRepo(repo, force: force, session: session, tracker: tracker)
                    schedulerQueue.async {
                        let removed = inFlight.removeValue(forKey: sessionID)
                        if removed == nil {
                            cancellingCount = max(0, cancellingCount - 1)
                        }
                        self.checkUpdatesInBackground(repo)
                        self.finalizeRefresh(for: repo, outcome: attempt.outcome, selectionMode: selectionMode)
                        if attempt.packagesUpdated {
                            tracker.incrementReposUpdated()
                        }
                        repo.releaseProgress = 0
                        repo.packagesProgress = 0
                        repo.releaseGPGProgress = 0
                        repo.startedRefresh = false
                        self.postProgressNotification(repo)
                        pump()
                        checkFinished()
                    }
                }
            }
            checkFinished()
        }

        timer = DispatchSource.makeTimerSource(queue: schedulerQueue)
        timer?.schedule(deadline: .now(), repeating: 0.5)
        timer?.setEventHandler {
            pump()
        }
        timer?.resume()
    }

    private func refreshRepo(
        _ repo: Repo,
        force: Bool,
        session: RepoRefreshSession,
        tracker: RepoRefreshTracker
    ) -> RepoRefreshAttempt {
        let start = Date()
        let dpkgArchitectures = DpkgWrapper.architecture
        let http522Treatment = RepoRefreshSettings.http522Treatment
        var issues: [RepoRefreshIssue] = []
        var failureCategory: RepoRefreshFailureCategory?

        func makeReport(succeeded: Bool) -> RepoRefreshReport {
            RepoRefreshReport(
                date: Date(),
                duration: Date().timeIntervalSince(start),
                succeeded: succeeded,
                category: failureCategory,
                issues: issues
            )
        }

        func fail(
            _ category: RepoRefreshFailureCategory,
            statusCode: Int?,
            issue: RepoRefreshIssue,
            reason: String
        ) -> RepoRefreshAttempt {
            failureCategory = category
            issues.append(issue)
            tracker.log(reason, type: .error)
            tracker.markError()
            let report = makeReport(succeeded: false)
            return RepoRefreshAttempt(
                outcome: .failure(category: category, statusCode: statusCode, reason: reason, report: report),
                report: report,
                packagesUpdated: false
            )
        }

        func cancelledAttempt(_ message: String) -> RepoRefreshAttempt {
            fail(
                .timeout,
                statusCode: nil,
                issue: RepoRefreshIssue(code: .timeout, message: message),
                reason: message
            )
        }

        func downloadFailureAttempt(_ kind: RepoDownloadResultKind, url: URL, error: Error?) -> RepoRefreshAttempt {
            let category = RepoRefreshFailurePolicy.category(for: kind, http522Treatment: http522Treatment)
            let code = RepoRefreshFailurePolicy.issueCode(for: kind, http522Treatment: http522Treatment)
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
                reason: message
            )
        }

        func download(
            _ url: URL,
            lastModified: String? = nil,
            progress: @escaping (DownloadProgress) -> Void
        ) -> RepoDownloadOutcome {
            var request = URLManager.urlRequest(url)
            if let lastModified = lastModified {
                NSLog("SileoLog: If-Modified-Since: \(lastModified) for \(url)")
                request.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since")
            }
            session.touch()
            let operation = RepoDownloadOperation(
                request: request,
                onProgress: progress,
                onActivity: { session.touch() }
            )
            session.install(operation)
            operation.start()
            let outcome = operation.wait()
            session.clearActive(operation)
            return outcome
        }

        guard let baseURL = repo.url ?? URL(string: repo.repoURL) else {
            let message = "Invalid repository URL for \(repo.rawURL)"
            return fail(.other, statusCode: nil, issue: RepoRefreshIssue(code: .other, message: message), reason: message)
        }

        // Stage 1: Release
        let releaseURL = baseURL.appendingPathComponent("Release")
        NSLog("SileoLog: releaseURL=\(releaseURL)")
        let releaseOutcome = download(releaseURL, progress: { progress in
            repo.releaseProgress = CGFloat(progress.fractionCompleted)
            self.postProgressNotification(repo)
        })

        let releaseFileURL: URL
        switch releaseOutcome {
        case .cancelled:
            return cancelledAttempt("Timed out waiting for Release from \(repo.repoURL)")
        case .failed(let status, let error):
            let kind = RepoDownloadClassifier.classify(status: status > 0 ? status : nil, error: error)
            return downloadFailureAttempt(kind, url: releaseURL, error: error)
        case .completed(let status, let fileURL):
            let kind = RepoDownloadClassifier.classify(status: status, error: nil)
            if case .data = kind {
                releaseFileURL = fileURL
            } else {
                if FileManager.default.fileExists(atPath: fileURL.path) {
                    try? FileManager.default.removeItem(at: fileURL)
                }
                return downloadFailureAttempt(kind, url: releaseURL, error: nil)
            }
        }

        guard let releaseContents = releaseFileURL.aptContents else {
            try? FileManager.default.removeItem(at: releaseFileURL)
            let message = "Could not parse release file from \(releaseURL)"
            return fail(.contentDamaged, statusCode: 200, issue: RepoRefreshIssue(code: .releaseMalformed, statusCode: 200, message: message), reason: message)
        }

        let releaseDoc: RepoReleaseDocument
        switch RepoReleaseDocument.parse(releaseContents) {
        case .success(let doc):
            releaseDoc = doc
        case .failure(let error):
            try? FileManager.default.removeItem(at: releaseFileURL)
            let message = "Could not parse release file from \(releaseURL): \(error)"
            return fail(.contentDamaged, statusCode: 200, issue: RepoRefreshIssue(code: .releaseMalformed, statusCode: 200, message: message), reason: message)
        }

        guard releaseDoc.fields["components"] != nil else {
            try? FileManager.default.removeItem(at: releaseFileURL)
            let message = "Could not parse release file from \(releaseURL): missing components"
            return fail(.contentDamaged, statusCode: 200, issue: RepoRefreshIssue(code: .releaseMalformed, statusCode: 200, message: message), reason: message)
        }

        guard let preferredArch = releaseDoc.preferredArchitecture(
            primary: dpkgArchitectures.primary.rawValue,
            foreign: dpkgArchitectures.foreign.map({ $0.rawValue })
        ) else {
            try? FileManager.default.removeItem(at: releaseFileURL)
            let message = "Didn't find availabile architectures in \(releaseDoc.fields["architectures"] ?? "") : \(releaseURL)"
            return fail(.contentDamaged, statusCode: 200, issue: RepoRefreshIssue(code: .noArchitecture, statusCode: 200, message: message), reason: message)
        }

        session.touch()

        // Reject a Release that is older than the cached copy.
        let releaseCacheURL = cacheFile(named: "Release", for: repo)
        if let oldContents = releaseCacheURL.aptContents,
           case .success(let oldDoc) = RepoReleaseDocument.parse(oldContents),
           let oldDate = oldDoc.date,
           let newDate = releaseDoc.date,
           newDate < oldDate {
            try? FileManager.default.removeItem(at: releaseFileURL)
            let message = "Release from \(repo.repoURL) is older than cached Release; keeping cached copy"
            return fail(.cdnInconsistent, statusCode: 200, issue: RepoRefreshIssue(code: .releaseOutdated, statusCode: 200, message: message), reason: message)
        }

        // save repo config for dists repo
        repo.preferredArch = preferredArch

        #if !targetEnvironment(simulator) && !TARGET_SANDBOX
        let extensions = ["zst", "xz", "lzma", "bz2", "gz", ""]
        #else
        let extensions = ["xz", "lzma", "bz2", "gz", ""]
        #endif
        let hashCache = RepoHashCacheStore.shared
        let packagesFileDst = cacheFile(named: "Packages", for: repo)

        func finishSuccess(packagesUpdated: Bool) -> RepoRefreshAttempt {
            let report = makeReport(succeeded: true)
            return RepoRefreshAttempt(outcome: .success(report: report), report: report, packagesUpdated: packagesUpdated)
        }

        func storeReleaseCache(from tempURL: URL) {
            replaceFileAsRoot(from: tempURL, to: releaseCacheURL)
            let releaseGPGFileDst = cacheFile(named: "Release.gpg", for: repo)
            if NO_PGP, FileManager.default.fileExists(atPath: releaseGPGFileDst.path) {
                deleteFileAsRoot(releaseGPGFileDst)
            }
        }

        func touchPackagesCache() {
            if FileManager.default.fileExists(atPath: packagesFileDst.path) {
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: packagesFileDst.path)
            }
        }

        // Early exit when the Release already lists the cached Packages hash.
        if !force,
           !repo.packageDict.isEmpty,
           repo.packagesExist,
           RepoRefreshCacheCheck.hasUnchangedPackages(
               release: releaseDoc,
               repoURL: baseURL,
               hashCache: hashCache,
               extensions: extensions
           ) {
            NSLog("SileoLog: breakOff=true, Packages hash not changed")
            session.touch()
            touchPackagesCache()
            repo.packagesProgress = 1
            self.postProgressNotification(repo)
            storeReleaseCache(from: releaseFileURL)
            try? FileManager.default.removeItem(at: releaseFileURL)
            repo.releaseProgress = 1
            self.postProgressNotification(repo)
            return finishSuccess(packagesUpdated: false)
        }

        // Stage 2: Packages index, trying supported compression suffixes.
        guard let packagesBaseURL = repo.packagesURL(arch: preferredArch) else {
            try? FileManager.default.removeItem(at: releaseFileURL)
            let message = "Could not find preferredArch for \(repo.repoURL)"
            return fail(.other, statusCode: nil, issue: RepoRefreshIssue(code: .packagesMissing, message: message), reason: message)
        }
        let lastModified = force ? nil : packagesLastUpdatedTime(repo)
        var succeededStatus = 0
        var succeededFileURL: URL?
        var succeededURL: URL?
        var succeededExtension = ""
        var lastFailureKind: RepoDownloadResultKind?
        var lastFailureError: Error?
        var lastFailureURL = packagesBaseURL

        for ext in extensions {
            if session.isCancelled {
                try? FileManager.default.removeItem(at: releaseFileURL)
                return cancelledAttempt("Timed out waiting for Packages from \(repo.repoURL)")
            }
            let fullURL: URL = ext.isEmpty ? packagesBaseURL : packagesBaseURL.appendingPathExtension(ext)
            let outcome = download(fullURL, lastModified: lastModified, progress: { progress in
                repo.packagesProgress = CGFloat(progress.fractionCompleted)
                self.postProgressNotification(repo)
            })
            switch outcome {
            case .cancelled:
                try? FileManager.default.removeItem(at: releaseFileURL)
                return cancelledAttempt("Timed out waiting for Packages from \(repo.repoURL)")
            case .completed(let status, let fileURL):
                let kind = RepoDownloadClassifier.classify(status: status, error: nil)
                if case .data = kind {
                    succeededStatus = status
                    succeededFileURL = fileURL
                    succeededURL = fullURL
                    succeededExtension = ext
                } else if case .notModified = kind {
                    // 304 Not Modified: keep the cached Packages file.
                    session.touch()
                    if FileManager.default.fileExists(atPath: fileURL.path) {
                        try? FileManager.default.removeItem(at: fileURL)
                    }
                    touchPackagesCache()
                    repo.packagesProgress = 1
                    self.postProgressNotification(repo)
                    storeReleaseCache(from: releaseFileURL)
                    try? FileManager.default.removeItem(at: releaseFileURL)
                    repo.releaseProgress = 1
                    self.postProgressNotification(repo)
                    return finishSuccess(packagesUpdated: false)
                } else {
                    lastFailureKind = kind
                    lastFailureURL = fullURL
                    if FileManager.default.fileExists(atPath: fileURL.path) {
                        try? FileManager.default.removeItem(at: fileURL)
                    }
                }
            case .failed(let status, let error):
                lastFailureKind = RepoDownloadClassifier.classify(status: status > 0 ? status : nil, error: error)
                lastFailureError = error
                lastFailureURL = fullURL
            }
            if succeededFileURL != nil {
                break
            }
        }

        guard let tempPackagesURL = succeededFileURL, let downloadedURL = succeededURL else {
            try? FileManager.default.removeItem(at: releaseFileURL)
            let kind = lastFailureKind ?? .unreachable(nil)
            return downloadFailureAttempt(kind, url: lastFailureURL, error: lastFailureError)
        }

        session.touch()

        // Stage 3: verify the downloaded index against the Release digest list.
        let repoURLString = repo.repoURL
        let substringOffset = repoURLString.hasSuffix("/") ? 0 : 1
        let relativePath: String
        if downloadedURL.absoluteString.hasPrefix(repoURLString) {
            relativePath = String(downloadedURL.absoluteString.dropFirst(repoURLString.count + substringOffset))
        } else {
            relativePath = downloadedURL.lastPathComponent
        }
        let verification = RepoIndexVerifier.verify(release: releaseDoc, fileName: relativePath) { digestKey in
            let hashType: HashType = digestKey == "sha512" ? .sha512 : .sha256
            return tempPackagesURL.hash(ofType: hashType, cancelled: {
                session.touch()
                return session.isCancelled
            })
        }
        if session.isCancelled {
            try? FileManager.default.removeItem(at: tempPackagesURL)
            try? FileManager.default.removeItem(at: releaseFileURL)
            return cancelledAttempt("Timed out waiting for Packages from \(repo.repoURL)")
        }
        switch verification {
        case .verified, .noDigests:
            break
        case .differs, .unlisted:
            let message = "Hash for \(relativePath) from \(repo.repoURL) is invalid!"
            let code: RepoRefreshIssue.Code = verification == .differs ? .digestMismatch : .indexUnverified
            try? FileManager.default.removeItem(at: tempPackagesURL)
            try? FileManager.default.removeItem(at: releaseFileURL)
            // Keep the existing packageDict and cached Packages file:
            // a digest mismatch is treated as CDN inconsistency, never as
            // a reason to delete usable local data.
            return fail(
                .cdnInconsistent,
                statusCode: succeededStatus,
                issue: RepoRefreshIssue(code: code, statusCode: succeededStatus, message: message),
                reason: message
            )
        }

        let hashToSave: RepoHashType = releaseDoc.digestFields["sha512"] != nil ? .sha512 : .sha256
        let actualHash = tempPackagesURL.hash(ofType: hashToSave.hashType, cancelled: {
            session.touch()
            return session.isCancelled
        })
        if session.isCancelled {
            try? FileManager.default.removeItem(at: tempPackagesURL)
            try? FileManager.default.removeItem(at: releaseFileURL)
            return cancelledAttempt("Timed out waiting for Packages from \(repo.repoURL)")
        }

        if !force,
           let actualHash = actualHash,
           !repo.packageDict.isEmpty,
           repo.packagesExist,
           let cachedHash = hashCache.storedHash(hashType: hashToSave.rawValue, repoURL: baseURL, ext: succeededExtension),
           cachedHash.lowercased() == actualHash.lowercased() {
            NSLog("SileoLog: skipPackages=true")
            try? FileManager.default.removeItem(at: tempPackagesURL)
            touchPackagesCache()
            storeReleaseCache(from: releaseFileURL)
            try? FileManager.default.removeItem(at: releaseFileURL)
            repo.packagesProgress = 1
            repo.releaseProgress = 1
            self.postProgressNotification(repo)
            return finishSuccess(packagesUpdated: false)
        }

        var decompressedURL = tempPackagesURL
        do {
            switch succeededExtension {
            case "zst":
                #if !targetEnvironment(simulator) && !TARGET_SANDBOX
                switch ZSTD.decompress(path: tempPackagesURL) {
                case .success(let url):
                    decompressedURL = url
                case .failure(let error):
                    throw error
                }
                #else
                throw NSError(domain: "SileoRepoRefresh", code: 1, userInfo: [NSLocalizedDescriptionKey: "zst is not supported on this platform"])
                #endif
            case "xz", "lzma":
                switch XZ.decompress(path: tempPackagesURL, type: succeededExtension == "xz" ? .xz : .lzma) {
                case .success(let url):
                    decompressedURL = url
                case .failure(let error):
                    throw error
                }
            case "bz2":
                switch BZIP.decompress(path: tempPackagesURL) {
                case .success(let url):
                    decompressedURL = url
                case .failure(let error):
                    throw error
                }
            case "gz":
                switch GZIP.decompress(path: tempPackagesURL) {
                case .success(let url):
                    decompressedURL = url
                case .failure(let error):
                    throw error
                }
            default:
                break
            }
        } catch {
            let message = "Could not decompress packages from \(repo.repoURL) (\(succeededExtension)): \(error.localizedDescription)"
            try? FileManager.default.removeItem(at: tempPackagesURL)
            try? FileManager.default.removeItem(at: releaseFileURL)
            return fail(
                .contentDamaged,
                statusCode: succeededStatus,
                issue: RepoRefreshIssue(code: .decompressionFailed, statusCode: succeededStatus, message: message),
                reason: message
            )
        }

        session.touch()
        let previousNewest = repo.allNewestPackages
        repo.packageDict = PackageListManager.readPackages(repoContext: repo, packagesFile: decompressedURL)
        let databaseChanges = Array(repo.allNewestPackages.values).filter { package -> Bool in
            if let tmp = previousNewest[package.package], tmp.version == package.version {
                return false
            }
            return true
        }
        DatabaseManager.shared.addToSaveQueue(packages: databaseChanges)
        self.update(repo)

        if let actualHash = actualHash {
            hashCache.store(hash: actualHash, hashType: hashToSave.rawValue, repoURL: baseURL, ext: succeededExtension)
        }

        replaceFileAsRoot(from: decompressedURL, to: packagesFileDst)
        if decompressedURL != tempPackagesURL, FileManager.default.fileExists(atPath: tempPackagesURL.path) {
            try? FileManager.default.removeItem(at: tempPackagesURL)
        }
        try? FileManager.default.removeItem(at: decompressedURL)
        storeReleaseCache(from: releaseFileURL)
        try? FileManager.default.removeItem(at: releaseFileURL)

        if preferredArch != dpkgArchitectures.primary.rawValue {
            let packages = PackageListManager.shared.packageList(identifier: "--contextRootHide", repoContext: repo)
            if packages.count > 0 {
                tracker.log("Didn't find availabile architectures in \(repo.releaseDict?["architectures"]) : \(releaseURL)", type: .warning)
                tracker.markError()
            }
        }

        repo.releaseProgress = 0
        repo.packagesProgress = 0
        repo.releaseGPGProgress = 0
        repo.startedRefresh = false
        self.postProgressNotification(repo)
        return finishSuccess(packagesUpdated: true)
    }

    private func replaceFileAsRoot(from: URL, to: URL) {
        if FileManager.default.fileExists(atPath: to.path) {
            deleteFileAsRoot(to)
        }
        moveFileAsRoot(from: from, to: to)
    }

    func update(
        force: Bool,
        forceReload: Bool,
        isBackground: Bool,
        selectionMode: RefreshSelectionMode = .activeOnly,
        repos: [Repo] = RepoManager.shared.repoList,
        completion: @escaping (Bool, NSAttributedString) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            PackageListManager.shared.initWait()
//            DispatchQueue.main.async {
                self._update(force: force, forceReload: forceReload, isBackground: isBackground, selectionMode: selectionMode, repos: repos, completion: completion)
//            }
        }
    }

    func isHashValid(hashKey: String, hashType: RepoHashType, url: URL, fileName: String) -> Bool {
        guard let refhash = url.hash(ofType: hashType.hashType) else { return false }

        let hashEntries = hashKey.components(separatedBy: "\n")

        return hashEntries.contains {
            var components = $0.components(separatedBy: " ")
            components.removeAll { $0.isEmpty }

            return components.count >= 3 &&
                   components[0] == refhash &&
                   components[2] == fileName
        }
    }
    
    public func parseListFile(at url: URL, isImporting: Bool = false) {
        // if we're importing, then it doesn't matter if the file is a cydia.list
        // otherwise, don't parse the file
        if Jailbreak.bootstrap == .procursus, !isImporting {
            guard url.lastPathComponent != "cydia.list" else {
                return
            }
        }
        guard let rawList = try? String(contentsOf: url) else { return }

        let repoEntries = rawList.components(separatedBy: .newlines)
        for repoEntry in repoEntries {
            let parts = repoEntry.trimmingCharacters(in: .whitespaces).components(separatedBy: .whitespaces).filter({$0.isEmpty==false})
            guard parts.count >= 3 else {
                continue
            }

            let type = parts[0]
            let uri = parts[1]
            let suite = parts[2]
            let components = (parts.count > 3) ? Array(parts[3...]) : nil

            parseRepoEntry(repoEntry, at: url, withTypes: [type], uris: [uri], suites: [suite], components: components)
        }
    }

    public func parsePlainTextFile(at url: URL) {
        guard let rawSources = try? String(contentsOf: url) else {
            return
        }
        
        for source in rawSources.components(separatedBy: .newlines) {
            let parts = source.trimmingCharacters(in: .whitespaces).components(separatedBy: .whitespaces).filter({$0.isEmpty==false})
            
            guard let uri = parts.first else { continue }
            
            guard let _ = URL(string: uri) else { continue }
            
            let suite = (parts.count > 1) ? parts[1] : "./"
            let components = (parts.count > 2) ? Array(parts[2...]) : nil
            
            parseRepoEntry(rawSources, at: url, withTypes: ["deb"], uris: [uri], suites: [suite], components: components)
        }
    }
    
    public func parseSourcesFile(at url: URL) {
        guard let rawSources = try? String(contentsOf: url) else {
            NSLog("SileoLog: [Sileo] \(#function): couldn't get rawSources. we are out of here!")
            return
        }
        let repoEntries = rawSources.components(separatedBy: "\n\n")
        for repoEntry in repoEntries where !repoEntry.isEmpty {
            guard let repoData = try? ControlFileParser.dictionary(controlFile: repoEntry, isReleaseFile: false).0,
                  let rawTypes = repoData["types"],
                  let rawUris = repoData["uris"],
                  let rawSuites = repoData["suites"],
                  let rawComponents = repoData["components"]
            else {
                print("\(#function): Couldn't parse repo data for Entry \(repoEntry)")
                continue
            }

            let types = rawTypes.components(separatedBy: " ")
            let uris = rawUris.components(separatedBy: " ")
            let suites = rawSuites.components(separatedBy: " ")

            let allComponents = rawComponents.components(separatedBy: " ")
            let components: [String]?
            if allComponents.count == 1 && allComponents[0] == "" {
                components = nil
            } else {
                components = allComponents
            }

            parseRepoEntry(repoEntry, at: url, withTypes: types, uris: uris, suites: suites, components: components)
        }
    }

    func writeListToFile() {
        repoListLock.wait()
        
        if Jailbreak.bootstrap != .elucubratus || Jailbreak.bootstrap != .unc0ver {
            var rawRepoList = ""
            var added: Set<String> = []
            for repo in repoList {
                guard URL(fileURLWithPath: repo.entryFile).lastPathComponent == "sileo.sources",
                      !added.contains(repo.rawEntry)
                else {
                    continue
                }
                rawRepoList += "\(repo.rawEntry)\n\n"
                added.insert(repo.rawEntry)
            }

            #if targetEnvironment(simulator) || TARGET_SANDBOX
            do {
                try rawRepoList.write(to: sourcesURL, atomically: true, encoding: .utf8)
            } catch {
                print("Couldn't save with \(error)")
            }
            
            #else

            let sileoList = "\(CommandPath.prefix)/etc/apt/sources.list.d/sileo.sources"
            let tempPath = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            do {
                try rawRepoList.write(to: tempPath, atomically: true, encoding: .utf8)
            } catch {
                return
            }
            
            #if targetEnvironment(macCatalyst)
            spawnAsRoot(args: [CommandPath.cp, "-f", rootfs("\(tempPath.path)"), rootfs("\(sileoList)")])
            #else
            spawnAsRoot(args: [CommandPath.cp, "--reflink=never", "-f", rootfs("\(tempPath.path)"), rootfs("\(sileoList)")])
            #endif
            spawnAsRoot(args: [CommandPath.chmod, "0644", rootfs("\(sileoList)")])

            #endif
        } else {
            // > but if you wanted to, just edit the cydia file too and update cydia's prefs
            let defaults = UserDefaults(suiteName: "com.saurik.Cydia")
            var sourcesDict = [String: Any]()
            var rawRepoList = ""
            var added: Set<String> = []
            
            for repo in repoList {
                let rawEntry = "deb \(repo.rawURL) \(repo.suite) \(repo.components.first ?? "")"
                if added.contains(rawEntry) { continue }
                rawRepoList += "\(rawEntry)\n"
                added.insert(rawRepoList)
                let dict: [String: Any] = [
                    "Distribution": repo.suite,
                    "Type": "deb",
                    "Sections": repo.components,
                    "URI": repo.rawURL
                ]
                sourcesDict["deb:\(repo.rawURL):\(repo.suite)"] = dict
            }
            defaults?.setValue(sourcesDict, forKey: "CydiaSources")
            defaults?.synchronize()
            
            let cydiaList = URL(fileURLWithPath: "/var/mobile/Library/Caches/com.saurik.Cydia/sources.list")
            try? rawRepoList.write(to: cydiaList, atomically: true, encoding: .utf8)
        }
        
        repoListLock.signal()
    }
    
    public func getUniqueName(repo: Repo) -> String {
        defer { repoListLock.signal() }
        repoListLock.wait()
        
        var uniqueUrl: String = repo.displayURL
        
        for repo2 in self.repoList {
            if repo.displayURL == repo2.displayURL && repo != repo2 {
                uniqueUrl = repo.url?.absoluteString ?? "?"
                break
            }
        }
        
        for repo2 in self.repoList {
            if repo.url == repo2.url && repo != repo2 {
                uniqueUrl = repo.primaryComponentURL?.absoluteString ?? "?"
                break
            }
        }
        
        if repo.repoName.isEmpty {
            return uniqueUrl
        }
        
        for repo2 in self.repoList {
            if repo.repoName == repo2.repoName && repo != repo2  {
                return uniqueUrl
            }
        }

        return repo.repoName
    }
}

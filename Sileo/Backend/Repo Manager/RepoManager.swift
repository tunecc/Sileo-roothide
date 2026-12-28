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

    typealias RefreshSelectionMode = RepoRefreshSelectionMode

    private enum RepoRefreshOutcome {
        case success(report: RepoRefreshReport)
        case failure(category: RepoRefreshFailureCategory, statusCode: Int?, reason: String?, report: RepoRefreshReport)
    }

    private struct RepoRefreshAttempt {
        let outcome: RepoRefreshOutcome
        let report: RepoRefreshReport
        let packagesUpdated: Bool
        let preferredIndexSuffix: String?
        let hostUnreachable: Bool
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
    private lazy var refreshStateStore = RepoRefreshStateStore(fileURL: refreshStateURL)
    private let refreshPipeline = RepoRefreshPipeline()
    /// Only one refresh round may be active at a time.
    let refreshRoundGate = RepoRefreshRoundGate()

    /// Per-round state shared with explicit priority jobs attached to a
    /// running round.
    private final class RefreshRoundContext {
        let tracker = RepoRefreshTracker()
        /// Failures are recorded once the round has finished, so a
        /// network-wide round of timeouts can be told apart from an
        /// individual source timing out.
        var pendingFailures: [(repo: Repo, outcome: RepoRefreshOutcome)] = []
    }

    private struct ActiveRefreshRound {
        let coordinator: RepoRefreshCoordinator
        let context: RefreshRoundContext
    }

    /// Holds the attempt produced by a coordinator job's `run` closure so the
    /// completion callback can finalize it.
    private final class RefreshAttemptBox {
        var attempt: RepoRefreshAttempt?
    }

    /// Explicit source refresh request that could not attach to a running
    /// round yet and waits for the next round to pick it up.
    private struct DeferredExplicitRefresh {
        let force: Bool
        let forceReload: Bool
        let repos: [Repo]
        let completion: (Bool, NSAttributedString) -> Void
    }

    /// Aggregates the outcome of one explicit refresh request across its
    /// sources so its completion callback fires exactly once.
    private final class ExplicitRefreshRequest {
        private let completion: (Bool, NSAttributedString) -> Void
        private var remaining: Int
        private var errorsFound = false
        private let errorOutput = NSMutableAttributedString()

        init(count: Int, completion: @escaping (Bool, NSAttributedString) -> Void) {
            self.completion = completion
            self.remaining = max(1, count)
        }

        func recordFailure(_ message: String) {
            errorsFound = true
            errorOutput.append(NSAttributedString(
                string: "Error: \(message)\n",
                attributes: [.foregroundColor: LogType.error.color]
            ))
        }

        func finishOne() {
            remaining -= 1
            guard remaining <= 0 else { return }
            let callback = completion
            let errors = errorsFound
            let output = errorOutput.copy() as? NSAttributedString ?? NSAttributedString()
            DispatchQueue.main.async {
                callback(errors, output)
            }
        }
    }

    /// Round currently owning the refresh gate, used to attach explicit source
    /// refresh requests as priority jobs. Guarded by `explicitRefreshLock`.
    private var activeRefreshRound: ActiveRefreshRound?
    private let explicitRefreshLock = NSLock()
    private var deferredExplicitRefreshes: [DeferredExplicitRefresh] = []

    private var refreshExtensions: [String] {
        #if !targetEnvironment(simulator) && !TARGET_SANDBOX
        return ["zst", "xz", "lzma", "bz2", "gz", ""]
        #else
        return ["xz", "lzma", "bz2", "gz", ""]
        #endif
    }
    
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

    private func pruneRefreshStates() {
        let validKeys = Set(repoListSnapshot().map { $0.refreshStateKey })
        refreshStateStore.prune(validKeys: validKeys)
    }

    func refreshState(for repo: Repo) -> RepoRefreshState {
        refreshStateStore.state(forKey: repo.refreshStateKey)
    }

    private func updateRefreshState(for repo: Repo, mutate: (inout RepoRefreshState) -> Void) -> (RepoRefreshState, RepoRefreshState) {
        refreshStateStore.update(forKey: repo.refreshStateKey, mutate: mutate)
    }

    private func clearRefreshState(for repo: Repo) {
        refreshStateStore.remove(forKey: repo.refreshStateKey)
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
        RepoRefreshConcurrency.base(
            isBackground: isBackground,
            override: RepoRefreshSettings.concurrencyOverride,
            network: RepoRefreshNetworkMonitor.shared.currentKind,
            repoCount: repoCount
        )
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

    private func recordRefreshSuccess(for repo: Repo, allowAutoEnable: Bool, report: RepoRefreshReport?, preferredIndexSuffix: String? = nil) {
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
            if let preferredIndexSuffix = preferredIndexSuffix {
                state.preferredIndexSuffix = preferredIndexSuffix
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
        let states = refreshStateStore.allStates()
        for (key, snapshot) in states where snapshot.lastHTTPStatusCode == 522 {
            refreshStateStore.update(forKey: key) { state in
                guard state.lastHTTPStatusCode == 522 else {
                    return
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
            }
        }
    }

    private func recordRefreshFailure(
        for repo: Repo,
        category: RepoRefreshFailureCategory,
        statusCode: Int?,
        reason: String?,
        report: RepoRefreshReport?,
        roundCongested: Bool = false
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
                settings: settings,
                roundCongested: roundCongested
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

    private func finalizeRefresh(for repo: Repo, outcome: RepoRefreshOutcome, selectionMode: RefreshSelectionMode, preferredIndexSuffix: String? = nil, roundCongested: Bool = false) {
        switch outcome {
        case .success(let report):
            recordRefreshSuccess(for: repo, allowAutoEnable: selectionMode != .activeOnly, report: report, preferredIndexSuffix: preferredIndexSuffix)
        case .failure(let category, let statusCode, let reason, let report):
            recordRefreshFailure(for: repo, category: category, statusCode: statusCode, reason: reason, report: report, roundCongested: roundCongested)
        }
    }

    func lastRefreshReport(for repo: Repo) -> RepoRefreshReport? {
        refreshState(for: repo).lastReport
    }

    private func refreshableRepos(from repos: [Repo], selectionMode: RefreshSelectionMode) -> [Repo] {
        repos.filter { repo in
            RepoRefreshSelectionPolicy.includes(
                disableReason: refreshState(for: repo).disableReason,
                mode: selectionMode
            )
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
    private func _update(
        force: Bool,
        forceReload: Bool,
        isBackground: Bool,
        selectionMode: RefreshSelectionMode,
        repos: [Repo],
        completion: @escaping (Bool, NSAttributedString) -> Void
    ) {
        fixLists()

        let context = RefreshRoundContext()
        let tracker = context.tracker
        let coordinator = RepoRefreshCoordinator()

        explicitRefreshLock.lock()
        activeRefreshRound = ActiveRefreshRound(coordinator: coordinator, context: context)
        let deferred = deferredExplicitRefreshes
        deferredExplicitRefreshes.removeAll()
        explicitRefreshLock.unlock()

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

        var jobs: [RepoRefreshCoordinator.Job] = []
        var seenURLs = Set<URL>()
        for repo in refreshable {
            guard let url = repo.url else {
                let reason = "Invalid repository URL for \(repo.rawURL)"
                tracker.log(reason, type: .error)
                tracker.markError()
                let report = RepoRefreshReport(
                    duration: 0,
                    succeeded: false,
                    category: .other,
                    issues: [RepoRefreshIssue(code: .other, message: reason)]
                )
                self.finalizeRefresh(
                    for: repo,
                    outcome: .failure(category: .other, statusCode: nil, reason: reason, report: report),
                    selectionMode: selectionMode
                )
                repo.releaseProgress = 0
                repo.packagesProgress = 0
                repo.releaseGPGProgress = 0
                repo.startedRefresh = false
                self.postProgressNotification(repo)
                continue
            }
            guard seenURLs.insert(url).inserted else { continue }
            let previousReport = self.refreshState(for: repo).lastReport
            let box = RefreshAttemptBox()
            let job = RepoRefreshCoordinator.Job(
                url: url,
                previousReport: previousReport,
                run: { session in
                    let attempt = self.refreshRepo(repo, force: force, session: session, tracker: tracker)
                    box.attempt = attempt
                    return RepoRefreshCoordinatorOutcome(
                        report: attempt.report,
                        hostUnreachable: attempt.hostUnreachable,
                        packagesUpdated: attempt.packagesUpdated
                    )
                },
                complete: { _ in
                    guard let attempt = box.attempt else { return }
                    self.checkUpdatesInBackground(repo)
                    switch attempt.outcome {
                    case .success:
                        self.finalizeRefresh(
                            for: repo,
                            outcome: attempt.outcome,
                            selectionMode: selectionMode,
                            preferredIndexSuffix: attempt.preferredIndexSuffix
                        )
                    case .failure:
                        // Failures are recorded once the round has finished,
                        // so a network-wide round of timeouts can be told
                        // apart from an individual source timing out.
                        context.pendingFailures.append((repo: repo, outcome: attempt.outcome))
                    }
                    if attempt.packagesUpdated {
                        tracker.incrementReposUpdated()
                    }
                    repo.releaseProgress = 0
                    repo.packagesProgress = 0
                    repo.releaseGPGProgress = 0
                    repo.startedRefresh = false
                    self.postProgressNotification(repo)
                },
                skip: {
                    tracker.log("Skipped \(repo.repoURL): host unreachable earlier in this round", type: .warning)
                    repo.releaseProgress = 0
                    repo.packagesProgress = 0
                    repo.releaseGPGProgress = 0
                    repo.startedRefresh = false
                    self.postProgressNotification(repo)
                }
            )
            jobs.append(job)
        }

        let timeoutSeconds = RepoRefreshSettings.timeoutSeconds
        let limits = RepoRefreshConcurrency.limits(
            isBackground: isBackground,
            override: RepoRefreshSettings.concurrencyOverride,
            network: RepoRefreshNetworkMonitor.shared.currentKind,
            timeoutSeconds: timeoutSeconds,
            repoCount: max(1, jobs.count)
        )

        // Explicit requests that arrived while this round was still starting
        // become priority jobs of this round.
        for request in deferred {
            self.attachExplicitRefresh(
                request,
                coordinator: coordinator,
                context: context
            )
        }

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
                    self.finishActiveRound()
                    completion(snapshot.errorsFound, snapshot.errorOutput)

                    // This method can be safely called on a non-main thread.
                    backgroundIdentifier.map(UIApplication.shared.endBackgroundTask)
                }
            }
        }

        coordinator.start(jobs: jobs, limits: limits, onIdle: { summary in
            let congested = RepoRefreshRoundPolicy.isCongested(summary)
            let failures = context.pendingFailures
            context.pendingFailures.removeAll()
            for pending in failures {
                self.finalizeRefresh(
                    for: pending.repo,
                    outcome: pending.outcome,
                    selectionMode: selectionMode,
                    roundCongested: congested
                )
            }
            completeOnMain()
        })
    }

    /// Starts a refresh round on a background queue once the package list is
    /// ready. Callers must hold the refresh round gate.
    private func startRound(
        force: Bool,
        forceReload: Bool,
        isBackground: Bool,
        selectionMode: RefreshSelectionMode,
        repos: [Repo],
        completion: @escaping (Bool, NSAttributedString) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            PackageListManager.shared.initWait()
            self._update(
                force: force,
                forceReload: forceReload,
                isBackground: isBackground,
                selectionMode: selectionMode,
                repos: repos,
                completion: completion
            )
        }
    }

    /// Releases the round gate and hands any explicit refresh request that
    /// arrived during round finalization to a new round.
    private func finishActiveRound() {
        explicitRefreshLock.lock()
        activeRefreshRound = nil
        refreshRoundGate.end()
        var shouldStart = false
        if !deferredExplicitRefreshes.isEmpty {
            shouldStart = refreshRoundGate.tryBegin()
        }
        explicitRefreshLock.unlock()
        if shouldStart {
            startRound(
                force: false,
                forceReload: false,
                isBackground: false,
                selectionMode: .explicit,
                repos: [],
                completion: { _, _ in }
            )
        }
    }

    /// Keeps an explicit request that could not attach to the round that was
    /// finalizing when it arrived, and starts a new round for it when idle.
    /// When a newer round is already active, the request attaches to it.
    private func deferExplicitRefresh(_ request: DeferredExplicitRefresh, rejectedBy coordinator: RepoRefreshCoordinator) {
        explicitRefreshLock.lock()
        if let active = activeRefreshRound, active.coordinator !== coordinator {
            explicitRefreshLock.unlock()
            attachExplicitRefresh(request, coordinator: active.coordinator, context: active.context)
            return
        }
        deferredExplicitRefreshes.append(request)
        var shouldStart = false
        if activeRefreshRound == nil && !refreshRoundGate.isRunning {
            shouldStart = refreshRoundGate.tryBegin()
        }
        explicitRefreshLock.unlock()
        if shouldStart {
            startRound(
                force: false,
                forceReload: false,
                isBackground: false,
                selectionMode: .explicit,
                repos: [],
                completion: { _, _ in }
            )
        }
    }

    /// Attaches an explicit source refresh request to the given round as
    /// priority jobs. When the round has already completed, the request is
    /// deferred to the next round.
    private func attachExplicitRefresh(
        _ request: DeferredExplicitRefresh,
        coordinator: RepoRefreshCoordinator,
        context: RefreshRoundContext
    ) {
        let requests = makePriorityRequests(for: request, context: context)
        guard !requests.isEmpty else { return }
        coordinator.submitPriority(requests) { [weak self] in
            self?.deferExplicitRefresh(request, rejectedBy: coordinator)
        }
    }

    private func makePriorityRequests(
        for request: DeferredExplicitRefresh,
        context: RefreshRoundContext
    ) -> [RepoRefreshCoordinator.PriorityRequest] {
        let refreshable = self.sortedRepoList(repos: refreshableRepos(from: request.repos, selectionMode: .explicit))
        var items: [(repo: Repo, url: URL)] = []
        var invalidReasons: [String] = []
        var seenURLs = Set<URL>()
        for repo in refreshable {
            guard let url = repo.url else {
                invalidReasons.append("Invalid repository URL for \(repo.rawURL)")
                continue
            }
            guard seenURLs.insert(url).inserted else { continue }
            items.append((repo: repo, url: url))
        }
        let aggregator = ExplicitRefreshRequest(
            count: items.count + invalidReasons.count,
            completion: request.completion
        )
        for reason in invalidReasons {
            aggregator.recordFailure(reason)
            aggregator.finishOne()
        }
        if items.isEmpty {
            if invalidReasons.isEmpty {
                aggregator.finishOne()
            }
            return []
        }
        let tracker = context.tracker
        let force = request.force
        return items.map { item in
            let repo = item.repo
            let box = RefreshAttemptBox()
            return RepoRefreshCoordinator.PriorityRequest(
                url: item.url,
                run: { session in
                    repo.startedRefresh = true
                    self.postProgressNotification(repo)
                    let attempt = self.refreshRepo(repo, force: force, session: session, tracker: tracker)
                    box.attempt = attempt
                    return RepoRefreshCoordinatorOutcome(
                        report: attempt.report,
                        hostUnreachable: attempt.hostUnreachable,
                        packagesUpdated: attempt.packagesUpdated
                    )
                },
                complete: { outcome in
                    if let attempt = box.attempt {
                        self.completePriorityAttempt(
                            repo: repo,
                            attempt: attempt,
                            selectionMode: .explicit,
                            context: context
                        )
                        if case .failure(_, _, let reason, let report) = attempt.outcome {
                            aggregator.recordFailure(reason ?? report.issues.first?.message ?? "Refresh failed")
                        }
                    } else if !outcome.report.succeeded {
                        aggregator.recordFailure(outcome.report.issues.first?.message ?? "Refresh failed")
                    }
                    aggregator.finishOne()
                },
                skip: {
                    aggregator.recordFailure("Skipped \(repo.repoURL): host unreachable earlier in this round")
                    aggregator.finishOne()
                },
                observeComplete: { outcome in
                    if !outcome.report.succeeded {
                        aggregator.recordFailure(outcome.report.issues.first?.message ?? "Refresh failed")
                    }
                    aggregator.finishOne()
                },
                observeSkip: {
                    aggregator.recordFailure("Skipped \(repo.repoURL): host unreachable earlier in this round")
                    aggregator.finishOne()
                }
            )
        }
    }

    /// Records and finalizes a priority job's attempt. Mirrors the normal
    /// job completion path, with the explicit request's selection mode.
    private func completePriorityAttempt(
        repo: Repo,
        attempt: RepoRefreshAttempt,
        selectionMode: RefreshSelectionMode,
        context: RefreshRoundContext
    ) {
        self.checkUpdatesInBackground(repo)
        switch attempt.outcome {
        case .success:
            self.finalizeRefresh(
                for: repo,
                outcome: attempt.outcome,
                selectionMode: selectionMode,
                preferredIndexSuffix: attempt.preferredIndexSuffix
            )
        case .failure:
            // Failures are recorded once the round has finished, so a
            // network-wide round of timeouts can be told apart from an
            // individual source timing out.
            context.pendingFailures.append((repo: repo, outcome: attempt.outcome))
        }
        if attempt.packagesUpdated {
            context.tracker.incrementReposUpdated()
        }
        repo.releaseProgress = 0
        repo.packagesProgress = 0
        repo.releaseGPGProgress = 0
        repo.startedRefresh = false
        self.postProgressNotification(repo)
    }

    // swiftlint:disable function_body_length
    private func refreshRepo(
        _ repo: Repo,
        force: Bool,
        session: RepoRefreshSession,
        tracker: RepoRefreshTracker
    ) -> RepoRefreshAttempt {
        guard let baseURL = repo.url else {
            let message = "Invalid repository URL for \(repo.rawURL)"
            tracker.log(message, type: .error)
            tracker.markError()
            let report = RepoRefreshReport(
                duration: 0,
                succeeded: false,
                category: .other,
                issues: [RepoRefreshIssue(code: .other, message: message)]
            )
            return RepoRefreshAttempt(
                outcome: .failure(category: .other, statusCode: nil, reason: message, report: report),
                report: report,
                packagesUpdated: false,
                preferredIndexSuffix: nil,
                hostUnreachable: false
            )
        }

        let dpkgArchitectures = DpkgWrapper.architecture
        let primaryArchitecture = dpkgArchitectures.primary.rawValue
        var foreignArchitectures = dpkgArchitectures.foreign.map { $0.rawValue }
        foreignArchitectures.removeAll { $0 == primaryArchitecture }
        foreignArchitectures.sort()
        let architectures = [primaryArchitecture] + foreignArchitectures
        let extensions = refreshExtensions
        let hashCache = RepoHashCacheStore.shared
        let releaseCacheURL = cacheFile(named: "Release", for: repo)
        let storedReleaseDate: Date? = {
            guard let contents = releaseCacheURL.aptContents,
                  case .success(let document) = RepoReleaseDocument.parse(contents) else {
                return nil
            }
            return document.date
        }()
        let state = refreshState(for: repo)
        let lastModified: String?
        if force || repo.components.count > 1 {
            lastModified = nil
        } else {
            lastModified = packagesLastUpdatedTime(repo)
        }

        var io = RepoRefreshPipelineIO()
        io.onReleaseProgress = { fraction in
            repo.releaseProgress = CGFloat(fraction)
            self.postProgressNotification(repo)
        }
        io.onPackagesProgress = { fraction in
            repo.packagesProgress = CGFloat(fraction)
            self.postProgressNotification(repo)
        }
        io.setPreferredArchitecture = { architecture in
            repo.preferredArch = architecture
        }
        io.hasUnchangedPackages = { release in
            !repo.packageDict.isEmpty && repo.packagesExist && RepoRefreshCacheCheck.hasUnchangedPackages(
                release: release,
                repoURL: baseURL,
                hashCache: hashCache,
                extensions: extensions
            )
        }
        io.cachedHashMatches = { suffix, hashType, actualHash in
            guard !repo.packageDict.isEmpty, repo.packagesExist else {
                return false
            }
            guard let cachedHash = hashCache.storedHash(hashType: hashType, repoURL: baseURL, ext: suffix) else {
                return false
            }
            return cachedHash.lowercased() == actualHash.lowercased()
        }
        io.decompress = { fileURL, suffix in
            switch suffix {
            case "zst":
                #if !targetEnvironment(simulator) && !TARGET_SANDBOX
                switch ZSTD.decompress(path: fileURL) {
                case .success(let url):
                    return url
                case .failure(let error):
                    throw error
                }
                #else
                throw NSError(domain: "SileoRepoRefresh", code: 1, userInfo: [NSLocalizedDescriptionKey: "zst is not supported on this platform"])
                #endif
            case "xz", "lzma":
                switch XZ.decompress(path: fileURL, type: suffix == "xz" ? .xz : .lzma) {
                case .success(let url):
                    return url
                case .failure(let error):
                    throw error
                }
            case "bz2":
                switch BZIP.decompress(path: fileURL) {
                case .success(let url):
                    return url
                case .failure(let error):
                    throw error
                }
            case "gz":
                switch GZIP.decompress(path: fileURL) {
                case .success(let url):
                    return url
                case .failure(let error):
                    throw error
                }
            default:
                return fileURL
            }
        }
        io.commitPackages = { decompressedURLs, suffix, hashType, actualHash in
            guard !decompressedURLs.isEmpty else {
                throw NSError(domain: "SileoRepoRefresh", code: 2, userInfo: [NSLocalizedDescriptionKey: "Empty package index"])
            }
            let parseURL: URL
            var mergedURL: URL?
            if decompressedURLs.count == 1 {
                parseURL = decompressedURLs[0]
            } else {
                let merged = FileManager.default.temporaryDirectory
                    .appendingPathComponent("SileoMergedPackages-\(UUID().uuidString)")
                var data = Data()
                for (index, url) in decompressedURLs.enumerated() {
                    if index > 0 {
                        data.append(Data("\n\n".utf8))
                    }
                    data.append(try Data(contentsOf: url))
                }
                try data.write(to: merged, options: .atomic)
                mergedURL = merged
                parseURL = merged
            }
            defer {
                if let mergedURL = mergedURL {
                    try? FileManager.default.removeItem(at: mergedURL)
                }
            }
            let packagesFileDst = self.cacheFile(named: "Packages", for: repo)
            let previousNewest = repo.allNewestPackages
            repo.packageDict = PackageListManager.readPackages(repoContext: repo, packagesFile: parseURL)
            let databaseChanges = Array(repo.allNewestPackages.values).filter { package -> Bool in
                if let tmp = previousNewest[package.package], tmp.version == package.version {
                    return false
                }
                return true
            }
            DatabaseManager.shared.addToSaveQueue(packages: databaseChanges)
            self.update(repo)
            if let hashType = hashType, let actualHash = actualHash {
                hashCache.store(hash: actualHash, hashType: hashType, repoURL: baseURL, ext: suffix)
            }
            if let mergedURL = mergedURL {
                self.replaceFileAsRoot(from: mergedURL, to: packagesFileDst)
            } else {
                self.replaceFileAsRoot(from: parseURL, to: packagesFileDst)
            }
            return true
        }
        io.storeRelease = { tempURL in
            self.replaceFileAsRoot(from: tempURL, to: releaseCacheURL)
            let releaseGPGFileDst = self.cacheFile(named: "Release.gpg", for: repo)
            if self.NO_PGP, FileManager.default.fileExists(atPath: releaseGPGFileDst.path) {
                deleteFileAsRoot(releaseGPGFileDst)
            }
        }
        io.touchPackagesCache = {
            let packagesFileDst = self.cacheFile(named: "Packages", for: repo)
            if FileManager.default.fileExists(atPath: packagesFileDst.path) {
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: packagesFileDst.path)
            }
        }
        io.log = { message, level in
            switch level {
            case .warning:
                tracker.log(message, type: .warning)
            case .error:
                tracker.log(message, type: .error)
                tracker.markError()
            }
        }

        let request = RepoRefreshPipelineRequest(
            baseURL: baseURL,
            isFlat: repo.isFlat,
            components: repo.components,
            architectures: architectures,
            primaryArchitecture: primaryArchitecture,
            foreignArchitectures: foreignArchitectures,
            extensions: extensions,
            preferredSuffix: state.preferredIndexSuffix,
            force: force,
            http522Treatment: RepoRefreshSettings.http522Treatment,
            storedReleaseDate: storedReleaseDate,
            lastModified: lastModified,
            initialCandidates: repo.indexCandidateGroups(release: nil, architectures: architectures),
            requestTimeout: RepoRefreshSettings.timeoutSeconds
        )
        let result = refreshPipeline.refresh(request: request, session: session, io: io)
        if result.succeeded {
            if let architecture = result.preferredArchitecture {
                repo.preferredArch = architecture
            }
            if let preferredArch = repo.preferredArch, preferredArch != primaryArchitecture, result.packagesUpdated {
                let packages = PackageListManager.shared.packageList(identifier: "--contextRootHide", repoContext: repo)
                if packages.count > 0 {
                    tracker.log(
                        "Didn't find availabile architectures in \(repo.releaseDict?["architectures"]) : \(baseURL.appendingPathComponent("Release"))",
                        type: .warning
                    )
                    tracker.markError()
                }
            }
            return RepoRefreshAttempt(
                outcome: .success(report: result.report),
                report: result.report,
                packagesUpdated: result.packagesUpdated,
                preferredIndexSuffix: result.rememberedSuffix,
                hostUnreachable: result.hostUnreachable
            )
        }
        let failure = result.failure
        let category = failure?.category ?? .other
        return RepoRefreshAttempt(
            outcome: .failure(
                category: category,
                statusCode: failure?.statusCode,
                reason: failure?.reason,
                report: result.report
            ),
            report: result.report,
            packagesUpdated: false,
            preferredIndexSuffix: nil,
            hostUnreachable: result.hostUnreachable
        )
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
        if selectionMode == .explicit {
            submitExplicitRefresh(
                force: force,
                forceReload: forceReload,
                repos: repos,
                completion: completion
            )
            return
        }
        guard refreshRoundGate.tryBegin() else {
            NSLog("SileoLog: ignoring refresh request: another refresh round is already running")
            DispatchQueue.main.async {
                completion(false, NSAttributedString())
            }
            return
        }
        startRound(
            force: force,
            forceReload: forceReload,
            isBackground: isBackground,
            selectionMode: selectionMode,
            repos: repos,
            completion: completion
        )
    }

    /// Handles a refresh request that explicitly names its sources. While a
    /// round is running, the request is attached to that round as priority
    /// jobs instead of being ignored; when idle it starts a round of its own.
    private func submitExplicitRefresh(
        force: Bool,
        forceReload: Bool,
        repos: [Repo],
        completion: @escaping (Bool, NSAttributedString) -> Void
    ) {
        let request = DeferredExplicitRefresh(
            force: force,
            forceReload: forceReload,
            repos: repos,
            completion: completion
        )
        explicitRefreshLock.lock()
        if let active = activeRefreshRound {
            explicitRefreshLock.unlock()
            attachExplicitRefresh(request, coordinator: active.coordinator, context: active.context)
            return
        }
        if refreshRoundGate.tryBegin() {
            explicitRefreshLock.unlock()
            startRound(
                force: force,
                forceReload: forceReload,
                isBackground: false,
                selectionMode: .explicit,
                repos: repos,
                completion: completion
            )
            return
        }
        // A round is finalizing or starting: hand the request to it.
        deferredExplicitRefreshes.append(request)
        explicitRefreshLock.unlock()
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

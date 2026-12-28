//
//  RepoRefreshCoordinator.swift
//  Sileo
//
//  Owns one refresh round's queue: activity-based scheduling, killing
//  stalled sources, and remembering hosts that gave no answer so the rest
//  of the same round skips them instead of waiting out the same silence.
//  Explicit source refresh requests submitted while a round is running are
//  inserted as priority jobs that start ahead of all normal pending sources
//  and do not wait for normal concurrency or per-host slots.
//

import Foundation

struct RepoRefreshCoordinatorOutcome {
    let report: RepoRefreshReport
    let hostUnreachable: Bool
    let packagesUpdated: Bool
}

final class RepoRefreshCoordinator {
    final class Job {
        let url: URL
        let previousReport: RepoRefreshReport?
        let run: (RepoRefreshSession) -> RepoRefreshCoordinatorOutcome
        private var completions: [(RepoRefreshCoordinatorOutcome) -> Void]
        private var skips: [() -> Void]
        /// True for jobs created from explicit refresh requests; they bypass
        /// normal concurrency and per-host limits and the unreachable-host skip.
        let isPriority: Bool

        init(
            url: URL,
            previousReport: RepoRefreshReport?,
            run: @escaping (RepoRefreshSession) -> RepoRefreshCoordinatorOutcome,
            complete: @escaping (RepoRefreshCoordinatorOutcome) -> Void,
            skip: @escaping () -> Void,
            isPriority: Bool = false
        ) {
            self.url = url
            self.previousReport = previousReport
            self.run = run
            self.completions = [complete]
            self.skips = [skip]
            self.isPriority = isPriority
        }

        /// Adds completion callbacks for an explicit request that reuses this
        /// pending, in-flight, or cancelling job instead of creating a
        /// duplicate. All callbacks run when the job completes or is skipped.
        func addObservers(
            complete: @escaping (RepoRefreshCoordinatorOutcome) -> Void,
            skip: @escaping () -> Void
        ) {
            completions.append(complete)
            skips.append(skip)
        }

        func notifyComplete(_ outcome: RepoRefreshCoordinatorOutcome) {
            let callbacks = completions
            completions = []
            skips = []
            for callback in callbacks {
                callback(outcome)
            }
        }

        func notifySkip() {
            let callbacks = skips
            skips = []
            completions = []
            for callback in callbacks {
                callback()
            }
        }
    }

    /// An explicit source refresh request submitted while a round is running.
    struct PriorityRequest {
        let url: URL
        /// Work to perform when the coordinator creates a new job for this request.
        let run: (RepoRefreshSession) -> RepoRefreshCoordinatorOutcome
        /// Full completion handler for a newly created job: records the result
        /// and reports it to the request.
        let complete: (RepoRefreshCoordinatorOutcome) -> Void
        let skip: () -> Void
        /// Called instead of `complete`/`skip` when an existing job for the same
        /// URL is reused (promoted, in-flight, or cancelling): recording and
        /// finalization belong to that existing job, so the request only needs
        /// its own completion reported.
        let observeComplete: (RepoRefreshCoordinatorOutcome) -> Void
        let observeSkip: () -> Void
    }

    private let queue: DispatchQueue
    private let runnerQueue: DispatchQueue
    private var pending: [Job] = []
    private var priorityPending: [Job] = []
    private var earlyPriorityRequests: [PriorityRequest] = []
    private var inFlight: [String: (session: RepoRefreshSession, job: Job)] = [:]
    private var killedJobs: [String: Job] = [:]
    private var cancellingCount = 0
    private var timer: DispatchSourceTimer?
    private var limits = RepoRefreshScheduler.Limits()
    private var hostGate = RepoHostFlightGate(limit: RepoRefreshConcurrency.defaultHostLimit)
    private var unreachableHosts = RepoUnreachableHostTracker()
    private var isFinished = true
    private var started = false
    private var completed = false
    private var summary = RepoRefreshRoundSummary()
    private var onIdle: ((RepoRefreshRoundSummary) -> Void)?
    private var selfRetain: RepoRefreshCoordinator?

    init(
        queue: DispatchQueue = DispatchQueue(label: "org.coolstar.SileoStore.repo-refresh-coordinator"),
        runnerQueue: DispatchQueue = DispatchQueue.global(qos: .userInitiated)
    ) {
        self.queue = queue
        self.runnerQueue = runnerQueue
    }

    func start(jobs: [Job], limits: RepoRefreshScheduler.Limits, onIdle: @escaping (RepoRefreshRoundSummary) -> Void) {
        queue.async {
            guard !self.started else { return }
            self.started = true
            self.isFinished = false
            self.completed = false
            self.limits = limits
            self.hostGate = RepoHostFlightGate(limit: limits.hostLimit)
            self.unreachableHosts = RepoUnreachableHostTracker()
            self.cancellingCount = 0
            self.killedJobs.removeAll()
            self.summary = RepoRefreshRoundSummary()
            self.onIdle = onIdle
            self.selfRetain = self

            // Resolve explicit requests that arrived before the round started:
            // replace a matching normal job with a priority job built from the
            // request (so the explicit force/selection semantics apply), reuse
            // an already queued priority job, otherwise add a priority job.
            var priorityJobs: [Job] = jobs.filter { $0.isPriority }
            var normalJobs: [Job] = jobs.filter { !$0.isPriority }
            for request in self.earlyPriorityRequests {
                if let index = normalJobs.firstIndex(where: { $0.url == request.url }) {
                    normalJobs.remove(at: index)
                    priorityJobs.insert(self.makePriorityJob(request), at: 0)
                    continue
                }
                if let existing = priorityJobs.first(where: { $0.url == request.url }) {
                    existing.addObservers(complete: request.observeComplete, skip: request.observeSkip)
                    continue
                }
                priorityJobs.append(self.makePriorityJob(request))
            }
            self.earlyPriorityRequests.removeAll()

            self.priorityPending = priorityJobs
            self.pending = self.ordered(normalJobs)

            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now(), repeating: 0.5)
            timer.setEventHandler { [weak self] in
                self?.pump()
            }
            self.timer = timer
            timer.resume()
            self.pump()
        }
    }

    /// Inserts explicit source refresh requests into this round. They run
    /// ahead of every normal pending source and start immediately regardless
    /// of the normal concurrency and per-host limits. A target already
    /// pending is promoted, and a target already in flight, cancelling, or
    /// queued as a priority receives the request's callbacks without a second
    /// refresh. When the round has already completed, `onRejected` is invoked
    /// so the caller can start a new round.
    func submitPriority(_ requests: [PriorityRequest], onRejected: @escaping () -> Void) {
        queue.async {
            guard !self.completed else {
                onRejected()
                return
            }
            guard self.started else {
                self.earlyPriorityRequests.append(contentsOf: requests)
                return
            }
            self.insertPriority(requests)
            if !self.isFinished {
                self.pump()
            }
        }
    }

    private func makePriorityJob(_ request: PriorityRequest) -> Job {
        Job(
            url: request.url,
            previousReport: nil,
            run: request.run,
            complete: request.complete,
            skip: request.skip,
            isPriority: true
        )
    }

    private func insertPriority(_ requests: [PriorityRequest]) {
        for request in requests {
            let url = request.url
            if let existing = self.inFlight.values.first(where: { $0.session.url == url })?.job {
                existing.addObservers(complete: request.observeComplete, skip: request.observeSkip)
                continue
            }
            if let killed = self.killedJobs.values.first(where: { $0.url == url }) {
                killed.addObservers(complete: request.observeComplete, skip: request.observeSkip)
                continue
            }
            if let index = self.priorityPending.firstIndex(where: { $0.url == url }) {
                let existing = self.priorityPending.remove(at: index)
                existing.addObservers(complete: request.observeComplete, skip: request.observeSkip)
                self.priorityPending.insert(existing, at: 0)
                continue
            }
            if let index = self.pending.firstIndex(where: { $0.url == url }) {
                self.pending.remove(at: index)
                self.priorityPending.insert(self.makePriorityJob(request), at: 0)
                continue
            }
            self.priorityPending.append(self.makePriorityJob(request))
        }
    }

    private func ordered(_ jobs: [Job]) -> [Job] {
        var byURL: [URL: Job] = [:]
        var urls: [URL] = []
        for job in jobs {
            if byURL[job.url] == nil {
                urls.append(job.url)
            }
            byURL[job.url] = job
        }
        var reports: [URL: RepoRefreshReport] = [:]
        for job in jobs {
            if let report = job.previousReport {
                reports[job.url] = report
            }
        }
        return RepoRefreshScheduler.order(urls, reports: reports).compactMap { byURL[$0] }
    }

    private func pump() {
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
                    hostGate.finish(RepoHostKey.key(for: entry.session.url))
                    killedJobs[id] = entry.job
                    entry.session.cancel()
                    cancellingCount += 1
                }
            }
        }
        startPriorityJobs()
        let currentDecision = RepoRefreshScheduler.decide(
            inFlight: inFlight.values.map { $0.session.flight },
            now: now,
            limits: limits
        )
        var slots = currentDecision.slots
        var index = 0
        while slots > 0 && index < pending.count {
            let job = pending[index]
            if unreachableHosts.isUnreachable(job.url) {
                pending.remove(at: index)
                job.notifySkip()
                continue
            }
            let host = RepoHostKey.key(for: job.url)
            guard hostGate.canStart(host) else {
                index += 1
                continue
            }
            pending.remove(at: index)
            hostGate.start(host)
            let session = RepoRefreshSession(url: job.url)
            let sessionID = session.id
            inFlight[sessionID] = (session: session, job: job)
            slots -= 1
            runnerQueue.async { [weak self] in
                let outcome = job.run(session)
                guard let self = self else { return }
                self.queue.async {
                    self.finish(sessionID: sessionID, outcome: outcome)
                }
            }
        }
        checkFinished()
    }

    /// Priority jobs bypass the normal concurrency limit, the per-host limit,
    /// and the round-wide unreachable-host skip: the user explicitly asked for
    /// these sources right now. They still occupy a host slot so normal jobs
    /// wait for them, and the scheduler still kills them when stalled.
    private func startPriorityJobs() {
        while !priorityPending.isEmpty {
            let job = priorityPending.removeFirst()
            let host = RepoHostKey.key(for: job.url)
            hostGate.start(host)
            let session = RepoRefreshSession(url: job.url)
            let sessionID = session.id
            inFlight[sessionID] = (session: session, job: job)
            runnerQueue.async { [weak self] in
                let outcome = job.run(session)
                guard let self = self else { return }
                self.queue.async {
                    self.finish(sessionID: sessionID, outcome: outcome)
                }
            }
        }
    }

    private func finish(sessionID: String, outcome: RepoRefreshCoordinatorOutcome) {
        var didComplete = false
        if let entry = inFlight.removeValue(forKey: sessionID) {
            hostGate.finish(RepoHostKey.key(for: entry.session.url))
            if outcome.hostUnreachable {
                unreachableHosts.markUnreachable(entry.session.url)
            }
            entry.job.notifyComplete(outcome)
            didComplete = true
        } else if let job = killedJobs.removeValue(forKey: sessionID) {
            cancellingCount = max(0, cancellingCount - 1)
            // Killed for stalling: report the cancelled attempt, but a
            // scheduler give-up says nothing about the host.
            job.notifyComplete(outcome)
            didComplete = true
        }
        if didComplete {
            summary.record(outcome.report)
        }
        pump()
    }

    private func checkFinished() {
        guard !isFinished, pending.isEmpty, priorityPending.isEmpty, earlyPriorityRequests.isEmpty,
              inFlight.isEmpty, cancellingCount == 0 else {
            return
        }
        isFinished = true
        completed = true
        timer?.cancel()
        timer = nil
        let callback = onIdle
        let finalSummary = summary
        onIdle = nil
        callback?(finalSummary)
        selfRetain = nil
    }
}

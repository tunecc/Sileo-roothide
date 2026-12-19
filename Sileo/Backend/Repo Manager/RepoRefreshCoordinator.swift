//
//  RepoRefreshCoordinator.swift
//  Sileo
//
//  Owns one refresh round's queue: activity-based scheduling, killing
//  stalled sources, and remembering hosts that gave no answer so the rest
//  of the same round skips them instead of waiting out the same silence.
//

import Foundation

struct RepoRefreshCoordinatorOutcome {
    let report: RepoRefreshReport
    let hostUnreachable: Bool
    let packagesUpdated: Bool
}

final class RepoRefreshCoordinator {
    struct Job {
        let url: URL
        let previousReport: RepoRefreshReport?
        let run: (RepoRefreshSession) -> RepoRefreshCoordinatorOutcome
        let complete: (RepoRefreshCoordinatorOutcome) -> Void
        let skip: () -> Void
    }

    private let queue: DispatchQueue
    private let runnerQueue: DispatchQueue
    private var pending: [Job] = []
    private var inFlight: [String: (session: RepoRefreshSession, job: Job)] = [:]
    private var killedJobs: [String: Job] = [:]
    private var cancellingCount = 0
    private var timer: DispatchSourceTimer?
    private var limits = RepoRefreshScheduler.Limits()
    private var unreachableHosts = RepoUnreachableHostTracker()
    private var isFinished = true
    private var started = false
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
            self.limits = limits
            self.unreachableHosts = RepoUnreachableHostTracker()
            self.cancellingCount = 0
            self.killedJobs.removeAll()
            self.summary = RepoRefreshRoundSummary()
            self.onIdle = onIdle
            self.selfRetain = self
            self.pending = self.ordered(jobs)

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
                    killedJobs[id] = entry.job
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
            let job = pending.removeFirst()
            if unreachableHosts.isUnreachable(job.url) {
                job.skip()
                continue
            }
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

    private func finish(sessionID: String, outcome: RepoRefreshCoordinatorOutcome) {
        var didComplete = false
        if let entry = inFlight.removeValue(forKey: sessionID) {
            if outcome.hostUnreachable {
                unreachableHosts.markUnreachable(entry.session.url)
            }
            entry.job.complete(outcome)
            didComplete = true
        } else if let job = killedJobs.removeValue(forKey: sessionID) {
            cancellingCount = max(0, cancellingCount - 1)
            // Killed for stalling: report the cancelled attempt, but a
            // scheduler give-up says nothing about the host.
            job.complete(outcome)
            didComplete = true
        }
        if didComplete {
            summary.record(outcome.report)
        }
        pump()
    }

    private func checkFinished() {
        guard !isFinished, pending.isEmpty, inFlight.isEmpty, cancellingCount == 0 else {
            return
        }
        isFinished = true
        timer?.cancel()
        timer = nil
        let callback = onIdle
        let finalSummary = summary
        onIdle = nil
        callback?(finalSummary)
        selfRetain = nil
    }
}

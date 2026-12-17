//
//  RepoRefreshTransport.swift
//  Sileo
//
//  Thin synchronous wrapper around EvanderDownloader used by the refresh
//  scheduler, plus per-source activity/cancellation state.
//

import Foundation
import Evander

enum RepoDownloadOutcome {
    case completed(status: Int, fileURL: URL)
    case failed(status: Int, error: Error?)
    case cancelled
}

final class RepoDownloadOperation {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private let request: URLRequest
    private let onProgress: ((DownloadProgress) -> Void)?
    private let onActivity: (() -> Void)?

    private var downloader: EvanderDownloader?
    private var finished = false
    private var cancelled = false
    private var outcome: RepoDownloadOutcome?

    init(
        request: URLRequest,
        onProgress: ((DownloadProgress) -> Void)? = nil,
        onActivity: (() -> Void)? = nil
    ) {
        self.request = request
        self.onProgress = onProgress
        self.onActivity = onActivity
    }

    func start() {
        guard let d = EvanderDownloader(request: request) else {
            finish(.failed(status: 0, error: nil))
            return
        }
        d.progressCallback = { [weak self] _, progress in
            self?.onProgress?(progress)
            self?.onActivity?()
        }
        d.didFinishCallback = { [weak self] _, status, url in
            self?.finish(.completed(status: status, fileURL: url))
        }
        d.errorCallback = { [weak self] _, status, error, url in
            if let url = url, FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.removeItem(at: url)
            }
            self?.finish(.failed(status: status, error: error))
        }
        d.waitingCallback = { [weak self] _, _ in
            self?.onActivity?()
        }

        lock.lock()
        if cancelled || finished {
            lock.unlock()
            finish(.cancelled)
            return
        }
        downloader = d
        d.make()
        d.resume()
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        cancelled = true
        finished = true
        outcome = .cancelled
        let d = downloader
        downloader = nil
        lock.unlock()
        d?.cancel()
        semaphore.signal()
    }

    /// Waits until the operation finishes or is cancelled. There is no fixed
    /// deadline here: the scheduler kills operations that stop making
    /// progress, while steadily progressing downloads are allowed to finish.
    func wait() -> RepoDownloadOutcome {
        while true {
            let signaled = semaphore.wait(timeout: .now() + 0.25) == .success
            lock.lock()
            let isCancelled = cancelled
            let result = outcome
            let isFinished = finished
            lock.unlock()
            if isCancelled {
                return .cancelled
            }
            if signaled || (isFinished && result != nil) {
                return result ?? .cancelled
            }
            if isFinished {
                return result ?? .cancelled
            }
        }
    }

    private func finish(_ result: RepoDownloadOutcome) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        outcome = result
        downloader = nil
        lock.unlock()
        semaphore.signal()
    }
}

final class RepoRefreshSession {
    let id = UUID().uuidString
    let url: URL
    private let lock = NSLock()
    private let started: Date
    private var lastActivity: Date
    private var cancelled = false
    private var active: RepoDownloadOperation?

    init(url: URL) {
        self.url = url
        self.started = Date()
        self.lastActivity = self.started
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    var flight: RepoRefreshScheduler.Flight {
        lock.lock()
        defer { lock.unlock() }
        return RepoRefreshScheduler.Flight(url: url, started: started, lastActivity: lastActivity)
    }

    func touch() {
        lock.lock()
        lastActivity = Date()
        lock.unlock()
    }

    func install(_ operation: RepoDownloadOperation) {
        lock.lock()
        let shouldCancel = cancelled
        if !shouldCancel {
            active = operation
        }
        lock.unlock()
        if shouldCancel {
            operation.cancel()
        }
    }

    func clearActive(_ operation: RepoDownloadOperation) {
        lock.lock()
        if active === operation {
            active = nil
        }
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let operation = active
        active = nil
        lock.unlock()
        operation?.cancel()
    }
}

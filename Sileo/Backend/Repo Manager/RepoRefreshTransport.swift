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
    private var active: [ObjectIdentifier: RepoDownloadOperation] = [:]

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
            active[ObjectIdentifier(operation)] = operation
        }
        lock.unlock()
        if shouldCancel {
            operation.cancel()
        }
    }

    func clearActive(_ operation: RepoDownloadOperation) {
        lock.lock()
        active.removeValue(forKey: ObjectIdentifier(operation))
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let operations = Array(active.values)
        active.removeAll()
        lock.unlock()
        operations.forEach { $0.cancel() }
    }

    /// Keeps the source marked as moving during long CPU work (hashing,
    /// decompression or parsing) that reports no progress of its own.
    func beating<T>(_ work: () throws -> T) rethrows -> T {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in
            self?.touch()
        }
        timer.resume()
        defer { timer.cancel() }
        return try work()
    }
}

/// Cancels the downloads of one probe branch without touching the rest of
/// the source's work (used when probing several index suffixes in parallel).
final class RepoRefreshCancelToken {
    private let lock = NSLock()
    private var cancelled = false
    private var operations: [ObjectIdentifier: RepoDownloadOperation] = [:]

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func register(_ operation: RepoDownloadOperation) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if cancelled {
            return false
        }
        operations[ObjectIdentifier(operation)] = operation
        return true
    }

    func unregister(_ operation: RepoDownloadOperation) {
        lock.lock()
        operations.removeValue(forKey: ObjectIdentifier(operation))
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let current = Array(operations.values)
        operations.removeAll()
        lock.unlock()
        current.forEach { $0.cancel() }
    }
}

/// One synchronous download used by the refresh pipeline. Injectable so the
/// pipeline can be exercised with a stub server in unit tests.
protocol RepoRefreshDownloading {
    func download(
        _ request: URLRequest,
        session: RepoRefreshSession,
        onProgress: ((Double) -> Void)?,
        cancelToken: RepoRefreshCancelToken?
    ) -> RepoDownloadOutcome
}

struct RepoRequestFetcher: RepoRefreshDownloading {
    func download(
        _ request: URLRequest,
        session: RepoRefreshSession,
        onProgress: ((Double) -> Void)?,
        cancelToken: RepoRefreshCancelToken?
    ) -> RepoDownloadOutcome {
        if session.isCancelled || cancelToken?.isCancelled == true {
            return .cancelled
        }
        let operation = RepoDownloadOperation(
            request: request,
            onProgress: { progress in
                onProgress?(progress.fractionCompleted)
            },
            onActivity: { session.touch() }
        )
        if let token = cancelToken, !token.register(operation) {
            return .cancelled
        }
        session.install(operation)
        operation.start()
        let outcome = operation.wait()
        session.clearActive(operation)
        cancelToken?.unregister(operation)
        return outcome
    }
}

//
//  RepoRefreshTransport.swift
//  Sileo
//
//  Synchronous download used by the refresh scheduler, plus per-source
//  activity/cancellation state. The refresh download runs on a
//  URLSessionDataTask so response headers and every received chunk report
//  activity to the scheduler (a download task only reports body progress).
//

import Foundation

enum RepoDownloadOutcome {
    case completed(status: Int, fileURL: URL)
    case failed(status: Int, error: Error?)
    case cancelled
}

final class RepoDownloadOperation: NSObject, URLSessionDataDelegate {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private let request: URLRequest
    private let onProgress: ((Double) -> Void)?
    private let onActivity: (() -> Void)?

    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var fileURL: URL?
    private var fileHandle: FileHandle?
    private var statusCode = 0
    private var totalBytes: Int64 = 0
    private var expectedBytes: Int64 = 0
    private var lastActivityReport: Date?
    private var finished = false
    private var cancelled = false
    private var outcome: RepoDownloadOutcome?

    init(
        request: URLRequest,
        onProgress: ((Double) -> Void)? = nil,
        onActivity: (() -> Void)? = nil
    ) {
        self.request = request
        self.onProgress = onProgress
        self.onActivity = onActivity
        super.init()
    }

    func start() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = max(1, request.timeoutInterval)
        let delegateQueue = OperationQueue()
        delegateQueue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: delegateQueue)
        let task = session.dataTask(with: request)

        lock.lock()
        if cancelled || finished {
            lock.unlock()
            session.invalidateAndCancel()
            finish(.cancelled)
            return
        }
        self.session = session
        self.task = task
        lock.unlock()
        task.resume()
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
        let session = self.session
        self.session = nil
        let task = self.task
        self.task = nil
        let handle = fileHandle
        fileHandle = nil
        let tempURL = fileURL
        fileURL = nil
        lock.unlock()
        task?.cancel()
        session?.invalidateAndCancel()
        try? handle?.close()
        if let tempURL = tempURL {
            try? FileManager.default.removeItem(at: tempURL)
        }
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
        lock.unlock()
        semaphore.signal()
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        let responseStatus = (response as? HTTPURLResponse)?.statusCode ?? 0
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SileoRepoRefresh-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try? FileHandle(forWritingTo: url)
        lock.lock()
        statusCode = responseStatus
        expectedBytes = response.expectedContentLength
        fileURL = url
        fileHandle = handle
        lock.unlock()
        // Headers arrived: the server answered and the request is moving.
        reportActivity(force: true)
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        let handle = fileHandle
        lock.unlock()
        try? handle?.write(contentsOf: data)
        lock.lock()
        totalBytes += Int64(data.count)
        let currentTotal = totalBytes
        let expected = expectedBytes
        lock.unlock()
        let fraction: Double
        if expected <= 0 || expected == NSURLSessionTransferSizeUnknown {
            fraction = 0
        } else {
            fraction = Double(currentTotal) / Double(expected)
        }
        onProgress?(fraction)
        reportActivity(force: false)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? statusCode
        let handle = fileHandle
        fileHandle = nil
        let tempURL = fileURL
        fileURL = nil
        let currentSession = self.session
        self.session = nil
        self.task = nil
        lock.unlock()
        try? handle?.close()
        currentSession?.finishTasksAndInvalidate()

        if let error = error {
            if let tempURL = tempURL {
                try? FileManager.default.removeItem(at: tempURL)
            }
            finish(.failed(status: status, error: error))
            return
        }
        if status == 200 || status == 206 || status == 304, let tempURL = tempURL {
            finish(.completed(status: status, fileURL: tempURL))
        } else {
            if let tempURL = tempURL {
                try? FileManager.default.removeItem(at: tempURL)
            }
            finish(.failed(status: status, error: nil))
        }
    }

    /// Tells the scheduler the server is alive: headers arrived, or body
    /// bytes are still flowing. Throttled so a fast download does not take
    /// the session lock on every chunk.
    private func reportActivity(force: Bool) {
        let now = Date()
        lock.lock()
        let due = force || lastActivityReport.map { now.timeIntervalSince($0) >= 0.25 } ?? true
        if due {
            lastActivityReport = now
        }
        lock.unlock()
        if due {
            onActivity?()
        }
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
            onProgress: onProgress,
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

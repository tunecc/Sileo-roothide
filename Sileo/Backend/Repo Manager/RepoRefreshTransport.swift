//
//  RepoRefreshTransport.swift
//  Sileo
//
//  Synchronous download used by the refresh scheduler, plus per-source
//  activity/cancellation state. Downloads share a pooled URLSession so TCP
//  and TLS connections are reused across requests and rounds; the session
//  delegate routes each task's callbacks back to its download operation.
//

import Foundation
import Network

enum RepoDownloadOutcome {
    case completed(status: Int, fileURL: URL)
    case failed(status: Int, error: Error?)
    case cancelled
}

// MARK: - Shared HTTP client

/// Pools URLSessions by request timeout. Requests with the same timeout share
/// one session (and therefore its connections); a different timeout gets its
/// own session so the configured per-request timeout keeps its old meaning.
final class RepoRefreshHTTPClient: NSObject, URLSessionDataDelegate {
    static let shared = RepoRefreshHTTPClient()

    /// Keep the per-host connection count polite. HTTP/2 multiplexes requests
    /// over one connection and ignores this property; the coordinator's
    /// per-host source limit covers HTTP/2 fairness.
    static let connectionsPerHost = 3

    private let lock = NSLock()
    private var handlers: [ObjectIdentifier: RepoDownloadOperation] = [:]
    private var sessions: [Int: URLSession] = [:]
    private let delegateQueue: OperationQueue

    override init() {
        let queue = OperationQueue()
        queue.name = "org.coolstar.SileoStore.repo-refresh-http"
        queue.qualityOfService = .utility
        queue.maxConcurrentOperationCount = 8
        delegateQueue = queue
        super.init()
    }

    /// Returns the pooled session for a request timeout. The timeout is
    /// rounded up to whole seconds so the session's
    /// `timeoutIntervalForRequest` matches the request's configured timeout.
    func session(for timeout: TimeInterval) -> URLSession {
        let key = max(1, Int(ceil(max(1, timeout))))
        lock.lock()
        defer { lock.unlock() }
        if let session = sessions[key] {
            return session
        }

        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = TimeInterval(key)
        configuration.httpMaximumConnectionsPerHost = Self.connectionsPerHost
        // The pipeline keeps its own hash cache. An HTTP cache on a reused
        // session could return a cached 304 or an old index, so every refresh
        // request must go to the network as before.
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData

        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: delegateQueue)
        sessions[key] = session
        return session
    }

    func register(_ operation: RepoDownloadOperation, task: URLSessionTask) {
        lock.lock()
        handlers[ObjectIdentifier(task)] = operation
        lock.unlock()
    }

    func unregister(task: URLSessionTask) {
        lock.lock()
        handlers.removeValue(forKey: ObjectIdentifier(task))
        lock.unlock()
    }

    func operation(for task: URLSessionTask) -> RepoDownloadOperation? {
        lock.lock()
        defer { lock.unlock() }
        return handlers[ObjectIdentifier(task)]
    }

    // MARK: URLSessionDataDelegate

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let operation = operation(for: dataTask) else {
            completionHandler(.cancel)
            return
        }
        operation.didReceive(response: response, completionHandler: completionHandler)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        operation(for: dataTask)?.didReceive(data: data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let operation = operation(for: task)
        operation?.didComplete(task: task, error: error)
        unregister(task: task)
    }
}

// MARK: - Network monitor

/// Samples the active network type once per refresh round. Wi-Fi and wired
/// Ethernet use the higher foreground default; cellular and other paths stay
/// conservative.
final class RepoRefreshNetworkMonitor {
    static let shared = RepoRefreshNetworkMonitor()

    private let lock = NSLock()
    private var _currentKind: RepoRefreshNetworkKind = .other
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "org.coolstar.SileoStore.repo-refresh-network")

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            let kind: RepoRefreshNetworkKind
            if path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet) {
                kind = .wifi
            } else if path.usesInterfaceType(.cellular) || path.isExpensive {
                kind = .cellular
            } else {
                kind = .other
            }
            self.lock.lock()
            self._currentKind = kind
            self.lock.unlock()
        }
        monitor.start(queue: queue)
    }

    var currentKind: RepoRefreshNetworkKind {
        lock.lock()
        defer { lock.unlock() }
        return _currentKind
    }
}

// MARK: - Download operation

final class RepoDownloadOperation {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private let request: URLRequest
    private let onProgress: ((Double) -> Void)?
    private let onActivity: (() -> Void)?
    private let client: RepoRefreshHTTPClient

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
        onActivity: (() -> Void)? = nil,
        client: RepoRefreshHTTPClient = .shared
    ) {
        self.request = request
        self.onProgress = onProgress
        self.onActivity = onActivity
        self.client = client
    }

    func start() {
        let session = client.session(for: request.timeoutInterval)
        let task = session.dataTask(with: request)
        client.register(self, task: task)

        lock.lock()
        if cancelled || finished {
            lock.unlock()
            client.unregister(task: task)
            task.cancel()
            finish(.cancelled)
            return
        }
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
        let task = self.task
        self.task = nil
        let handle = fileHandle
        fileHandle = nil
        let tempURL = fileURL
        fileURL = nil
        lock.unlock()
        task?.cancel()
        if let task = task {
            client.unregister(task: task)
        }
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

    // MARK: - URLSession callbacks (routed by RepoRefreshHTTPClient)

    func didReceive(
        response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        let responseStatus = (response as? HTTPURLResponse)?.statusCode ?? 0
        lock.lock()
        if cancelled || finished {
            lock.unlock()
            completionHandler(.cancel)
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SileoRepoRefresh-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try? FileHandle(forWritingTo: url)
        statusCode = responseStatus
        expectedBytes = response.expectedContentLength
        fileURL = url
        fileHandle = handle
        lock.unlock()
        // Headers arrived: the server answered and the request is moving.
        reportActivity(force: true)
        completionHandler(.allow)
    }

    func didReceive(data: Data) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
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

    func didComplete(task: URLSessionTask, error: Error?) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? statusCode
        let handle = fileHandle
        fileHandle = nil
        let tempURL = fileURL
        fileURL = nil
        self.task = nil
        lock.unlock()
        try? handle?.close()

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
    /// the operation lock on every chunk.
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

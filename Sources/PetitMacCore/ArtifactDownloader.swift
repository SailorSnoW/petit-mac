import Foundation

public enum DownloadError: LocalizedError, Equatable {
    case invalidHTTPResponse(statusCode: Int)
    case invalidWindowsExecutable
    case cancelled

    public var isCancelled: Bool {
        if case .cancelled = self { return true }
        return false
    }

    public var errorDescription: String? {
        switch self {
        case .invalidHTTPResponse(let statusCode):
            "Server error while downloading (HTTP \(statusCode))."
        case .invalidWindowsExecutable:
            "Downloaded file is not a valid Windows executable (.exe)."
        case .cancelled:
            "Download cancelled."
        }
    }
}

public protocol ArtifactDownloading: Sendable {
    func download(
        artifact: UpstreamArtifact,
        to destinationURL: URL,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> URL

    func downloadLatestExecutable(
        from url: URL,
        to destinationURL: URL,
        expectedByteCount: Int64,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> URL
}

public final class URLSessionArtifactDownloader: ArtifactDownloading, @unchecked Sendable {
    public init() {}

    public func download(
        artifact: UpstreamArtifact,
        to destinationURL: URL,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> URL {
        try Task.checkCancellation()
        let fileManager = FileManager.default
        try fileManager.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        if fileManager.fileExists(atPath: destinationURL.path) {
            if (try? ChecksumVerifier.verify(
                fileURL: destinationURL,
                expectedSHA256: artifact.sha256
            )) != nil {
                onProgress(
                    DownloadProgress(
                        bytesReceived: artifact.expectedByteCount,
                        totalBytes: artifact.expectedByteCount,
                        bytesPerSecond: 0
                    )
                )
                return destinationURL
            }
            try? fileManager.removeItem(at: destinationURL)
        }

        try await performDownload(
            from: artifact.url,
            to: destinationURL,
            expectedTotalBytes: artifact.expectedByteCount,
            configuration: .default,
            onProgress: onProgress
        )

        try ChecksumVerifier.verify(fileURL: destinationURL, expectedSHA256: artifact.sha256)
        return destinationURL
    }

    public func downloadLatestExecutable(
        from url: URL,
        to destinationURL: URL,
        expectedByteCount: Int64 = 230_000_000,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> URL {
        try Task.checkCancellation()
        let fileManager = FileManager.default
        try fileManager.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if fileManager.fileExists(atPath: destinationURL.path) {
            try? fileManager.removeItem(at: destinationURL)
        }

        try await performDownload(
            from: url,
            to: destinationURL,
            expectedTotalBytes: expectedByteCount,
            configuration: .ephemeral,
            onProgress: onProgress
        )

        guard ExecutableValidator.isValidWindowsExecutable(at: destinationURL) else {
            try? fileManager.removeItem(at: destinationURL)
            throw DownloadError.invalidWindowsExecutable
        }

        return destinationURL
    }

    private func performDownload(
        from url: URL,
        to destinationURL: URL,
        expectedTotalBytes: Int64,
        configuration: URLSessionConfiguration,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws {
        let coordinator = DownloadCoordinator(
            destinationURL: destinationURL,
            expectedTotalBytes: expectedTotalBytes,
            onProgress: onProgress
        )

        let session = URLSession(
            configuration: configuration,
            delegate: coordinator,
            delegateQueue: nil
        )
        defer { session.finishTasksAndInvalidate() }

        let task = session.downloadTask(with: url)

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                coordinator.start(task: task, continuation: continuation)
            }
        } onCancel: {
            coordinator.cancel(task: task)
        }
    }
}

private final class DownloadCoordinator: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destinationURL: URL
    private let expectedTotalBytes: Int64
    private let onProgress: @Sendable (DownloadProgress) -> Void

    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var completionResult: Result<Void, Error>?
    private var isCancelled = false
    private var startedAt = Date()
    private var lastReportedAt = Date.distantPast
    private var moveError: Error?

    init(
        destinationURL: URL,
        expectedTotalBytes: Int64,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) {
        self.destinationURL = destinationURL
        self.expectedTotalBytes = expectedTotalBytes
        self.onProgress = onProgress
    }

    func start(task: URLSessionDownloadTask, continuation: CheckedContinuation<Void, Error>) {
        enum StartAction {
            case resumeTask
            case completeImmediately(Result<Void, Error>)
        }

        let action: StartAction = lock.withLock {
            if let existing = completionResult {
                return .completeImmediately(existing)
            }
            if isCancelled {
                completionResult = .failure(DownloadError.cancelled)
                return .completeImmediately(.failure(DownloadError.cancelled))
            }
            self.continuation = continuation
            self.startedAt = Date()
            self.lastReportedAt = .distantPast
            return .resumeTask
        }

        switch action {
        case .resumeTask:
            task.resume()
        case .completeImmediately(let result):
            continuation.resume(with: result)
        }
    }

    func cancel(task: URLSessionDownloadTask) {
        lock.withLock {
            isCancelled = true
        }
        task.cancel()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        if let httpResponse = downloadTask.response as? HTTPURLResponse,
            !(200...299).contains(httpResponse.statusCode)
        {
            lock.withLock {
                if moveError == nil {
                    moveError = DownloadError.invalidHTTPResponse(
                        statusCode: httpResponse.statusCode
                    )
                }
            }
            downloadTask.cancel()
            return
        }

        let now = Date()
        let shouldEmit: (Bool, Double) = lock.withLock {
            let elapsedSinceReport = now.timeIntervalSince(lastReportedAt)
            let totalElapsed = max(now.timeIntervalSince(startedAt), 0.1)
            let isComplete =
                totalBytesExpectedToWrite > 0 && totalBytesWritten >= totalBytesExpectedToWrite
            if elapsedSinceReport >= 0.1 || isComplete {
                lastReportedAt = now
                return (true, Double(totalBytesWritten) / totalElapsed)
            }
            return (false, 0)
        }

        guard shouldEmit.0 else { return }

        let total =
            totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : expectedTotalBytes
        onProgress(
            DownloadProgress(
                bytesReceived: totalBytesWritten,
                totalBytes: total,
                bytesPerSecond: shouldEmit.1
            )
        )
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let httpResponse = downloadTask.response as? HTTPURLResponse,
            !(200...299).contains(httpResponse.statusCode)
        {
            lock.withLock {
                moveError = DownloadError.invalidHTTPResponse(statusCode: httpResponse.statusCode)
            }
            return
        }

        let fileManager = FileManager.default
        do {
            if fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.removeItem(at: destinationURL)
            }
            try fileManager.moveItem(at: location, to: destinationURL)
        } catch {
            lock.withLock {
                moveError = error
            }
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        let (cont, result): (CheckedContinuation<Void, Error>?, Result<Void, Error>) =
            lock.withLock {
                let resolved: Result<Void, Error>
                if let storedMoveError = moveError {
                    resolved = .failure(storedMoveError)
                } else if let error {
                    let nsError = error as NSError
                    if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                        resolved = .failure(DownloadError.cancelled)
                    } else {
                        resolved = .failure(error)
                    }
                } else {
                    resolved = .success(())
                }

                completionResult = resolved
                let current = continuation
                continuation = nil
                return (current, resolved)
            }

        cont?.resume(with: result)
    }
}

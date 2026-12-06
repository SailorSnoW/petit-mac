import Foundation

public enum DownloadError: LocalizedError {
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
            "Erreur serveur lors du téléchargement (HTTP \(statusCode))."
        case .invalidWindowsExecutable:
            "Le fichier téléchargé n'est pas un exécutable Windows (.exe) valide."
        case .cancelled:
            "Téléchargement annulé."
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
        let fileManager = FileManager.default
        let directory = destinationURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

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

        let coordinator = DownloadCoordinator(
            destinationURL: destinationURL,
            expectedTotalBytes: artifact.expectedByteCount,
            onProgress: onProgress
        )

        let session = URLSession(
            configuration: .default,
            delegate: coordinator,
            delegateQueue: nil
        )
        defer { session.finishTasksAndInvalidate() }

        let task = session.downloadTask(with: artifact.url)

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                coordinator.start(continuation: continuation)
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }

        try ChecksumVerifier.verify(fileURL: destinationURL, expectedSHA256: artifact.sha256)
        return destinationURL
    }

    public func downloadLatestExecutable(
        from url: URL,
        to destinationURL: URL,
        expectedByteCount: Int64 = 230_000_000,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> URL {
        let fileManager = FileManager.default
        let directory = destinationURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        if fileManager.fileExists(atPath: destinationURL.path) {
            try? fileManager.removeItem(at: destinationURL)
        }

        let coordinator = DownloadCoordinator(
            destinationURL: destinationURL,
            expectedTotalBytes: expectedByteCount,
            onProgress: onProgress
        )

        let session = URLSession(
            configuration: .ephemeral,
            delegate: coordinator,
            delegateQueue: nil
        )
        defer { session.finishTasksAndInvalidate() }

        let task = session.downloadTask(with: url)

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                coordinator.start(continuation: continuation)
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }

        let handle = try FileHandle(forReadingFrom: destinationURL)
        defer { try? handle.close() }
        let header = try handle.read(upToCount: 2) ?? Data()
        guard header.count == 2, header[0] == 0x4D, header[1] == 0x5A else {
            try? fileManager.removeItem(at: destinationURL)
            throw DownloadError.invalidWindowsExecutable
        }

        return destinationURL
    }
}

private final class DownloadCoordinator: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destinationURL: URL
    private let expectedTotalBytes: Int64
    private let onProgress: @Sendable (DownloadProgress) -> Void

    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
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

    func start(continuation: CheckedContinuation<Void, Error>) {
        lock.withLock {
            self.continuation = continuation
            self.startedAt = Date()
            self.lastReportedAt = .distantPast
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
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
        let (cont, storedMoveError): (CheckedContinuation<Void, Error>?, Error?) = lock.withLock {
            let current = continuation
            continuation = nil
            return (current, moveError)
        }

        guard let cont else { return }

        if let error {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                cont.resume(throwing: DownloadError.cancelled)
            } else {
                cont.resume(throwing: error)
            }
        } else if let storedMoveError {
            cont.resume(throwing: storedMoveError)
        } else {
            cont.resume(returning: ())
        }
    }
}

import Darwin
import Foundation

public struct CommandResult: Sendable, Equatable {
    public let exitCode: Int32
    public let output: String

    public init(exitCode: Int32, output: String) {
        self.exitCode = exitCode
        self.output = output
    }

    public func tailOutput(maxLines: Int = 3) -> String {
        output
            .split(separator: "\n")
            .suffix(max(1, maxLines))
            .joined(separator: " | ")
    }
}

public enum CommandError: LocalizedError {
    case nonZeroExit(executable: String, exitCode: Int32, tailOutput: String)

    public var errorDescription: String? {
        switch self {
        case .nonZeroExit(let executable, let exitCode, let tailOutput):
            if tailOutput.isEmpty {
                return "\(executable) exited with code \(exitCode)."
            }
            return "\(executable) failed (exit code \(exitCode)): \(tailOutput)"
        }
    }
}

public protocol CommandRunning: Sendable {
    func run(
        executableURL: URL,
        arguments: [String],
        currentDirectoryURL: URL?,
        environment: [String: String]?,
        onOutputLine: (@Sendable (String) -> Void)?
    ) async throws -> CommandResult
}

extension CommandRunning {
    public func run(
        executableURL: URL,
        arguments: [String],
        currentDirectoryURL: URL? = nil,
        environment: [String: String]? = nil,
        onOutputLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> CommandResult {
        try await run(
            executableURL: executableURL,
            arguments: arguments,
            currentDirectoryURL: currentDirectoryURL,
            environment: environment,
            onOutputLine: onOutputLine
        )
    }
}

public struct ProcessCommandRunner: CommandRunning {
    private let maxRetainedLines: Int

    public init(maxRetainedLines: Int = 200) {
        self.maxRetainedLines = max(1, maxRetainedLines)
    }

    public func run(
        executableURL: URL,
        arguments: [String],
        currentDirectoryURL: URL? = nil,
        environment: [String: String]? = nil,
        onOutputLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> CommandResult {
        try Task.checkCancellation()

        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        process.currentDirectoryURL = currentDirectoryURL
        if let environment {
            var merged = ProcessInfo.processInfo.environment
            for (key, value) in environment {
                merged[key] = value
            }
            process.environment = merged
        }

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        let lineBuffer = LineAccumulator(
            maxRetainedLines: maxRetainedLines,
            onLine: onOutputLine
        )
        let readHandle = pipe.fileHandleForReading
        let writeHandle = pipe.fileHandleForWriting
        let state = ProcessRunState(process: process)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard state.markStartingIfNotCancelled() else {
                    try? readHandle.close()
                    try? writeHandle.close()
                    continuation.resume(throwing: CancellationError())
                    return
                }

                let ioQueue = DispatchQueue(label: "dev.petitmac.command-runner.io")
                let readFD = readHandle.fileDescriptor
                Self.setNonBlocking(fd: readFD)

                let readSource = DispatchSource.makeReadSource(
                    fileDescriptor: readFD,
                    queue: ioQueue
                )
                let pipeState = PipeReadState()

                readSource.setEventHandler {
                    guard !pipeState.eofReached else { return }
                    let (chunk, reachedEOF) = Self.readAvailablePipeData(
                        fd: readFD,
                        maxBytes: Self.maxEventReadBytes
                    )
                    if !chunk.isEmpty {
                        lineBuffer.append(chunk)
                    }
                    if reachedEOF {
                        pipeState.eofReached = true
                        readSource.cancel()
                    }
                }

                readSource.setCancelHandler {
                    try? readHandle.close()
                }

                process.terminationHandler = { terminatedProcess in
                    ioQueue.async {
                        if !pipeState.eofReached {
                            let remaining = Self.drainBufferedPipeData(
                                fd: readFD,
                                maxBytes: Self.maxTerminationDrainBytes
                            )
                            if !remaining.isEmpty {
                                lineBuffer.append(remaining)
                            }
                            pipeState.eofReached = true
                            readSource.cancel()
                        }

                        let combinedOutput = lineBuffer.finish()
                        if state.consumeWasCancelled() {
                            continuation.resume(throwing: CancellationError())
                        } else {
                            continuation.resume(
                                returning: CommandResult(
                                    exitCode: terminatedProcess.terminationStatus,
                                    output: combinedOutput
                                )
                            )
                        }
                    }
                }

                readSource.activate()

                do {
                    try process.run()
                    try? writeHandle.close()
                    state.markStartedAndTerminateIfCancelled()
                } catch {
                    ioQueue.async {
                        if !pipeState.eofReached {
                            pipeState.eofReached = true
                            readSource.cancel()
                        }
                    }
                    try? writeHandle.close()
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            state.cancel()
        }
    }

    private static let maxEventReadBytes = 262_144
    private static let maxTerminationDrainBytes = 1_048_576

    private static func setNonBlocking(fd: Int32) {
        guard fd >= 0 else { return }
        let flags = fcntl(fd, F_GETFL)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }
    }

    private static func readAvailablePipeData(fd: Int32, maxBytes: Int) -> (Data, Bool) {
        guard fd >= 0 else { return (Data(), true) }

        var collected = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)

        while collected.count < maxBytes {
            let toRead = min(buffer.count, maxBytes - collected.count)
            let bytesRead = Darwin.read(fd, &buffer, toRead)
            if bytesRead > 0 {
                collected.append(contentsOf: buffer[0..<bytesRead])
            } else if bytesRead == 0 {
                return (collected, true)
            } else {
                let err = errno
                if err == EINTR {
                    continue
                }
                if err == EAGAIN || err == EWOULDBLOCK {
                    return (collected, false)
                }
                return (collected, true)
            }
        }

        return (collected, false)
    }

    /// Drains any bytes already buffered in the kernel pipe without blocking on EOF
    /// (which would deadlock if a detached child process such as wineserver inherited the FD).
    private static func drainBufferedPipeData(fd: Int32, maxBytes: Int) -> Data {
        guard fd >= 0 else { return Data() }

        var collected = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)

        while collected.count < maxBytes {
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&pfd, 1, 0)
            if ready < 0 {
                if errno == EINTR { continue }
                break
            }
            guard ready > 0, (pfd.revents & Int16(POLLIN)) != 0 else {
                break
            }
            let toRead = min(buffer.count, maxBytes - collected.count)
            let bytesRead = Darwin.read(fd, &buffer, toRead)
            if bytesRead > 0 {
                collected.append(contentsOf: buffer[0..<bytesRead])
            } else if bytesRead < 0 && errno == EINTR {
                continue
            } else {
                break
            }
        }

        return collected
    }
}

private final class PipeReadState: @unchecked Sendable {
    var eofReached = false
}

private final class ProcessRunState: @unchecked Sendable {
    private let lock = NSLock()
    private let process: Process
    private var isCancelled = false
    private var isStarted = false

    init(process: Process) {
        self.process = process
    }

    func markStartingIfNotCancelled() -> Bool {
        lock.withLock {
            !isCancelled
        }
    }

    func markStartedAndTerminateIfCancelled() {
        let shouldTerminate = lock.withLock {
            isStarted = true
            return isCancelled
        }
        if shouldTerminate && process.isRunning {
            process.terminate()
        }
    }

    func cancel() {
        let shouldTerminate = lock.withLock {
            isCancelled = true
            return isStarted
        }
        if shouldTerminate && process.isRunning {
            process.terminate()
        }
    }

    func consumeWasCancelled() -> Bool {
        lock.withLock { isCancelled }
    }
}

private final class LineAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private let maxRetainedLines: Int
    private var pending = Data()
    private var retainedLines: [String] = []
    private let onLine: (@Sendable (String) -> Void)?

    init(maxRetainedLines: Int, onLine: (@Sendable (String) -> Void)?) {
        self.maxRetainedLines = maxRetainedLines
        self.onLine = onLine
    }

    func append(_ data: Data) {
        let emitted: [String] = lock.withLock {
            pending.append(data)
            var newLines: [String] = []
            var cursor = pending.startIndex
            while let newlineIndex = pending[cursor...].firstIndex(of: 0x0A) {
                let slice = pending[cursor..<newlineIndex]
                cursor = pending.index(after: newlineIndex)
                let text = String(decoding: slice, as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    appendRetainedLocked(text)
                    newLines.append(text)
                }
            }
            if cursor > pending.startIndex {
                pending.removeSubrange(pending.startIndex..<cursor)
            }
            return newLines
        }

        if let onLine {
            for line in emitted {
                onLine(line)
            }
        }
    }

    func finish() -> String {
        let trailing: String? = lock.withLock {
            guard !pending.isEmpty else { return nil }
            let text = String(decoding: pending, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            pending.removeAll()
            if !text.isEmpty {
                appendRetainedLocked(text)
                return text
            }
            return nil
        }

        if let trailing, let onLine {
            onLine(trailing)
        }

        return lock.withLock {
            retainedLines.joined(separator: "\n")
        }
    }

    private func appendRetainedLocked(_ line: String) {
        retainedLines.append(line)
        if retainedLines.count > maxRetainedLines {
            retainedLines.removeFirst(retainedLines.count - maxRetainedLines)
        }
    }
}

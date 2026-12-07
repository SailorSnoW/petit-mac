import Darwin
import Foundation

public struct CommandResult: Sendable, Equatable {
    public let exitCode: Int32
    public let output: String

    public init(exitCode: Int32, output: String) {
        self.exitCode = exitCode
        self.output = output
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

    func run(
        executableURL: URL,
        arguments: [String],
        currentDirectoryURL: URL?,
        onOutputLine: (@Sendable (String) -> Void)?
    ) async throws -> CommandResult
}

extension CommandRunning {
    public func run(
        executableURL: URL,
        arguments: [String],
        currentDirectoryURL: URL?,
        environment: [String: String]?,
        onOutputLine: (@Sendable (String) -> Void)?
    ) async throws -> CommandResult {
        try await run(
            executableURL: executableURL,
            arguments: arguments,
            currentDirectoryURL: currentDirectoryURL,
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
        onOutputLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> CommandResult {
        try await run(
            executableURL: executableURL,
            arguments: arguments,
            currentDirectoryURL: currentDirectoryURL,
            environment: nil,
            onOutputLine: onOutputLine
        )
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

        readHandle.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            lineBuffer.append(data)
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { terminatedProcess in
                    readHandle.readabilityHandler = nil
                    let remaining = Self.drainBufferedPipeData(from: readHandle)
                    if !remaining.isEmpty {
                        lineBuffer.append(remaining)
                    }
                    try? readHandle.close()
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

                guard state.markStartingIfNotCancelled() else {
                    readHandle.readabilityHandler = nil
                    try? readHandle.close()
                    try? writeHandle.close()
                    continuation.resume(throwing: CancellationError())
                    return
                }

                do {
                    try process.run()
                    try? writeHandle.close()
                    state.markStartedAndTerminateIfCancelled()
                } catch {
                    readHandle.readabilityHandler = nil
                    try? readHandle.close()
                    try? writeHandle.close()
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            state.cancel()
        }
    }

    /// Drains any bytes already buffered in the kernel pipe without blocking on EOF
    /// (which would deadlock if a detached child process such as wineserver inherited the FD).
    private static func drainBufferedPipeData(from handle: FileHandle) -> Data {
        let fd = handle.fileDescriptor
        guard fd >= 0 else { return Data() }

        var collected = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)

        while true {
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&pfd, 1, 0)
            guard ready > 0, (pfd.revents & Int16(POLLIN)) != 0 else {
                break
            }
            let bytesRead = Darwin.read(fd, &buffer, buffer.count)
            if bytesRead > 0 {
                collected.append(contentsOf: buffer[0..<bytesRead])
            } else {
                break
            }
        }

        return collected
    }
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
            while let newlineIndex = pending.firstIndex(of: 0x0A) {
                let slice = pending.prefix(upTo: newlineIndex)
                pending.removeSubrange(...newlineIndex)
                let text = String(decoding: slice, as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    appendRetainedLocked(text)
                    newLines.append(text)
                }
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

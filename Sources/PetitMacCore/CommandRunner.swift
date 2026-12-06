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
                return "\(executable) s'est terminé avec le code \(exitCode)."
            }
            return "\(executable) a échoué (code \(exitCode)) : \(tailOutput)"
        }
    }
}

public protocol CommandRunning: Sendable {
    func run(
        executableURL: URL,
        arguments: [String],
        currentDirectoryURL: URL?,
        onOutputLine: (@Sendable (String) -> Void)?
    ) async throws -> CommandResult
}

public struct ProcessCommandRunner: CommandRunning {
    public init() {}

    public func run(
        executableURL: URL,
        arguments: [String],
        currentDirectoryURL: URL? = nil,
        onOutputLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> CommandResult {
        try Task.checkCancellation()

        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        process.currentDirectoryURL = currentDirectoryURL

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        let lineBuffer = LineAccumulator(onLine: onOutputLine)
        let readHandle = pipe.fileHandleForReading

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
                    let remaining = readHandle.readDataToEndOfFile()
                    if !remaining.isEmpty {
                        lineBuffer.append(remaining)
                    }
                    let combinedOutput = lineBuffer.finish()
                    continuation.resume(
                        returning: CommandResult(
                            exitCode: terminatedProcess.terminationStatus,
                            output: combinedOutput
                        )
                    )
                }

                do {
                    try process.run()
                } catch {
                    readHandle.readabilityHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
        }
    }
}

private final class LineAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = Data()
    private var allLines: [String] = []
    private let onLine: (@Sendable (String) -> Void)?

    init(onLine: (@Sendable (String) -> Void)?) {
        self.onLine = onLine
    }

    func append(_ data: Data) {
        let emitted: [String] = lock.withLock {
            pending.append(data)
            var newLines: [String] = []
            while let newlineIndex = pending.firstIndex(of: 0x0A) {
                let slice = pending.prefix(upTo: newlineIndex)
                pending.removeSubrange(...newlineIndex)
                if let text = String(data: slice, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                    !text.isEmpty
                {
                    allLines.append(text)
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
            let text = String(data: pending, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            pending.removeAll()
            if let text, !text.isEmpty {
                allLines.append(text)
                return text
            }
            return nil
        }

        if let trailing, let onLine {
            onLine(trailing)
        }

        return lock.withLock {
            allLines.joined(separator: "\n")
        }
    }
}

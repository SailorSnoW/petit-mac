import Foundation
import PetitMacCore
import Testing

@Test
func processCommandRunnerStreamsLinesAndCapturesOutput() async throws {
    let runner = ProcessCommandRunner()
    let streamed = LockedBox<[String]>([])

    let result = try await runner.run(
        executableURL: URL(fileURLWithPath: "/bin/sh"),
        arguments: ["-c", "echo first-line; echo second-line >&2"],
        currentDirectoryURL: nil
    ) { line in
        streamed.withLock { $0.append(line) }
    }

    #expect(result.exitCode == 0)
    #expect(result.output.contains("first-line"))
    #expect(result.output.contains("second-line"))
    #expect(streamed.withLock { $0.count } == 2)
}

@Test
func processCommandRunnerThrowsCancellationErrorWhenTaskCancelled() async {
    let runner = ProcessCommandRunner()
    let task = Task {
        try await runner.run(
            executableURL: URL(fileURLWithPath: "/bin/sleep"),
            arguments: ["10"],
            currentDirectoryURL: nil
        )
    }

    try? await Task.sleep(for: .milliseconds(120))
    task.cancel()

    do {
        _ = try await task.value
        Issue.record("Expected CancellationError to be thrown")
    } catch is CancellationError {
        // Expected
    } catch {
        Issue.record("Expected CancellationError, got: \(error)")
    }
}

@Test
func processCommandRunnerPreservesNonUTF8Lines() async throws {
    let runner = ProcessCommandRunner()
    let result = try await runner.run(
        executableURL: URL(fileURLWithPath: "/bin/sh"),
        arguments: ["-c", "printf 'prefix-\\377-suffix\\n'"],
        currentDirectoryURL: nil
    )

    #expect(result.exitCode == 0)
    #expect(result.output.contains("prefix-"))
    #expect(result.output.contains("-suffix"))
}

@Test
func processCommandRunnerCapsRetainedLines() async throws {
    let runner = ProcessCommandRunner(maxRetainedLines: 5)
    let result = try await runner.run(
        executableURL: URL(fileURLWithPath: "/bin/sh"),
        arguments: ["-c", "i=1; while [ $i -le 25 ]; do echo line-$i; i=$((i+1)); done"],
        currentDirectoryURL: nil
    )

    #expect(result.exitCode == 0)
    let lines = result.output.split(separator: "\n")
    #expect(lines.count == 5)
    #expect(lines.first == "line-21")
    #expect(lines.last == "line-25")
}

@Test
func processCommandRunnerDoesNotDeadlockOnInheritedPipeFD() async throws {
    let runner = ProcessCommandRunner()
    let result = try await runner.run(
        executableURL: URL(fileURLWithPath: "/bin/sh"),
        arguments: ["-c", "echo parent-done; (/bin/sleep 2 &) ; exit 0"],
        currentDirectoryURL: nil
    )

    #expect(result.exitCode == 0)
    #expect(result.output.contains("parent-done"))
}

@Test
func processCommandRunnerCapturesHighVolumeOutputWithoutLoss() async throws {
    let runner = ProcessCommandRunner(maxRetainedLines: 500)
    let streamedCount = LockedBox<Int>(0)
    let result = try await runner.run(
        executableURL: URL(fileURLWithPath: "/bin/sh"),
        arguments: ["-c", "seq 1 400; printf 'trailing-no-newline'"],
        currentDirectoryURL: nil
    ) { _ in
        streamedCount.withLock { $0 += 1 }
    }

    #expect(result.exitCode == 0)
    #expect(streamedCount.withLock { $0 } == 401)
    let lines = result.output.split(separator: "\n")
    #expect(lines.count == 401)
    #expect(lines.first == "1")
    #expect(lines.last == "trailing-no-newline")
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    func withLock<T>(_ body: (inout Value) -> T) -> T {
        lock.withLock {
            body(&value)
        }
    }
}

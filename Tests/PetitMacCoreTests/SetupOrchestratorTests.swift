import Foundation
import PetitMacCore
import Testing

@Test
func orchestratorPreparesFullWrapperAndBindsHoYoPlay() async throws {
    let tempRoot = try makeTempDirectory(prefix: "petitmac-orch-full")
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    let wrapperURL = tempRoot.appendingPathComponent("PetitPlanet.app", isDirectory: true)
    let cacheDir = tempRoot.appendingPathComponent("Cache", isDirectory: true)

    let downloader = MockDownloader(executableResult: .success(Data([0x4D, 0x5A, 0x00, 0x00])))
    let runner = MockCommandRunner { executable, arguments in
        try simulateToolExecution(
            executable: executable,
            arguments: arguments,
            wrapperURL: wrapperURL,
            shouldInstallHoYoPlay: true
        )
    }

    let orchestrator = SetupOrchestrator(
        configuration: .defaultConfiguration,
        downloader: downloader,
        runner: runner,
        inspector: MockSystemInspector(base: WrapperInspector(homeDirectory: tempRoot)),
        cacheDirectory: cacheDir
    )

    let updates = ThreadSafeList<(SetupStepID, StepStatus)>()
    let callbacks = SetupCallbacks(
        onStepUpdate: { step, status in updates.append((step, status)) },
        onLog: { _, _ in }
    )

    let inspection = try await orchestrator.prepareWrapper(at: wrapperURL, callbacks: callbacks)

    #expect(inspection.isReadyToLaunch)
    #expect(inspection.hasPrefix)
    #expect(inspection.hasVCRuntime)
    #expect(inspection.hasHoYoPlay)
    #expect(inspection.settings?.programPath == "/Program Files/HoYoPlay/launcher.exe")
    #expect(inspection.settings?.enableRetinaMode == true)
    #expect(WineRegistryManager.readRetinaMode(wrapperURL: wrapperURL) == true)
    #expect(runner.invocations.contains { $0.arguments == ["WSS-winetricks", "vcrun2022"] })
    #expect(
        FileManager.default.isExecutableFile(
            atPath: WrapperPaths(wrapperURL: wrapperURL).winetricksURL.path))
    #expect(downloader.downloadedArtifacts.contains(LauncherConfiguration.pinnedWinetricks.name))

    let finalStatuses = Dictionary(
        updates.snapshot().map { ($0.0, $0.1) },
        uniquingKeysWith: { _, latest in latest }
    )
    for step in SetupStepID.allCases {
        #expect(finalStatuses[step]?.isCompleted == true)
    }
}

@Test
func orchestratorRecoversMissingPrefixWithoutRedownloadingBundle() async throws {
    let tempRoot = try makeTempDirectory(prefix: "petitmac-orch-prefix")
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    let wrapperURL = tempRoot.appendingPathComponent("PetitPlanet.app", isDirectory: true)
    let cacheDir = tempRoot.appendingPathComponent("Cache", isDirectory: true)
    try seedPartialWrapperWithoutPrefix(at: wrapperURL)

    let downloader = MockDownloader(
        executableResult: .failure(DownloadError.invalidHTTPResponse(statusCode: 503)))
    let runner = MockCommandRunner { executable, arguments in
        try simulateToolExecution(
            executable: executable,
            arguments: arguments,
            wrapperURL: wrapperURL,
            shouldInstallHoYoPlay: false
        )
    }

    let orchestrator = SetupOrchestrator(
        configuration: .defaultConfiguration,
        downloader: downloader,
        runner: runner,
        inspector: MockSystemInspector(base: WrapperInspector(homeDirectory: tempRoot)),
        cacheDirectory: cacheDir
    )

    let updates = ThreadSafeList<(SetupStepID, StepStatus)>()
    let callbacks = SetupCallbacks(
        onStepUpdate: { step, status in updates.append((step, status)) },
        onLog: { _, _ in }
    )

    let inspection = try await orchestrator.prepareWrapper(at: wrapperURL, callbacks: callbacks)

    // Template & engine must NOT be re-downloaded when wrapper + wine already exist.
    #expect(!downloader.downloadedArtifacts.contains(LauncherConfiguration.pinnedTemplate.name))
    #expect(!downloader.downloadedArtifacts.contains(LauncherConfiguration.pinnedEngine.name))
    // Prefix creation MUST have been invoked and succeeded.
    #expect(runner.invocations.contains { $0.arguments == ["WSS-wineprefixcreate"] })
    #expect(inspection.hasPrefix)
    #expect(inspection.hasVCRuntime)
    // Failed automatic HoYoPlay download must fall back to manual waitingForUser.
    #expect(!inspection.hasHoYoPlay)
    let lastHoYoPlayStatus = updates.snapshot().last { $0.0 == .installHoYoPlay }?.1
    if case .waitingForUser = lastHoYoPlayStatus {
        // Expected
    } else {
        Issue.record(
            "Expected installHoYoPlay to end in .waitingForUser, got \(String(describing: lastHoYoPlayStatus))"
        )
    }
}

@Test
func orchestratorMarksStepFailedOnDownloadError() async throws {
    let tempRoot = try makeTempDirectory(prefix: "petitmac-orch-fail")
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    let wrapperURL = tempRoot.appendingPathComponent("PetitPlanet.app", isDirectory: true)
    let cacheDir = tempRoot.appendingPathComponent("Cache", isDirectory: true)

    let downloader = MockDownloader(
        artifactError: DownloadError.invalidHTTPResponse(statusCode: 500)
    )
    let runner = MockCommandRunner { _, _ in CommandResult(exitCode: 0, output: "") }

    let orchestrator = SetupOrchestrator(
        configuration: .defaultConfiguration,
        downloader: downloader,
        runner: runner,
        inspector: MockSystemInspector(base: WrapperInspector(homeDirectory: tempRoot)),
        cacheDirectory: cacheDir
    )

    let updates = ThreadSafeList<(SetupStepID, StepStatus)>()
    let callbacks = SetupCallbacks(
        onStepUpdate: { step, status in updates.append((step, status)) },
        onLog: { _, _ in }
    )

    await #expect(throws: DownloadError.self) {
        _ = try await orchestrator.prepareWrapper(at: wrapperURL, callbacks: callbacks)
    }

    let lastTemplateStatus = updates.snapshot().last { $0.0 == .downloadTemplate }?.1
    #expect(lastTemplateStatus?.isFailed == true)
}

@Test
func orchestratorUpdateEnginePreservesPrefixAndRollsBackOnFailure() async throws {
    let tempRoot = try makeTempDirectory(prefix: "petitmac-orch-engine")
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    let wrapperURL = tempRoot.appendingPathComponent("PetitPlanet.app", isDirectory: true)
    let cacheDir = tempRoot.appendingPathComponent("Cache", isDirectory: true)
    try seedPartialWrapperWithoutPrefix(at: wrapperURL)
    let paths = WrapperPaths(wrapperURL: wrapperURL)
    try FileManager.default.createDirectory(at: paths.prefixURL, withIntermediateDirectories: true)
    try Data("user-save".utf8).write(to: paths.systemRegistryURL)

    let newEngine = UpstreamArtifact(
        name: "WS12WineSikarugir11.0_2.tar.xz",
        version: "11.0_2",
        url: URL(string: "https://example.com/engine.tar.xz")!,
        expectedByteCount: 100,
        sha256: String(repeating: "a", count: 64)
    )

    // 1. Failure during extraction leaves original wine intact.
    let failingRunner = MockCommandRunner { executable, arguments in
        if executable.lastPathComponent == "tar" {
            return CommandResult(exitCode: 1, output: "corrupt archive")
        }
        return CommandResult(exitCode: 0, output: "")
    }
    let failingOrchestrator = SetupOrchestrator(
        downloader: MockDownloader(),
        runner: failingRunner,
        inspector: MockSystemInspector(base: WrapperInspector(homeDirectory: tempRoot)),
        cacheDirectory: cacheDir
    )

    await #expect(throws: CommandError.self) {
        _ = try await failingOrchestrator.updateEngine(
            to: newEngine,
            in: wrapperURL,
            onProgress: { _, _ in },
            onLog: { _, _ in }
        )
    }
    #expect(try String(contentsOf: paths.wineVersionURL, encoding: .utf8) == "11.0_1")

    // 2. Successful engine update stops wineserver, updates wine version, and keeps prefix intact.
    let succeedingRunner = MockCommandRunner { executable, arguments in
        if executable.lastPathComponent == "tar",
            let destIndex = arguments.firstIndex(of: "-C"),
            destIndex + 1 < arguments.count
        {
            let dest = URL(fileURLWithPath: arguments[destIndex + 1])
            let bundle = dest.appendingPathComponent("wswine.bundle", isDirectory: true)
            try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
            try Data("wine sikarugir 11.0 (revision 2)\n".utf8).write(
                to: bundle.appendingPathComponent("version")
            )
        }
        return CommandResult(exitCode: 0, output: "")
    }
    let succeedingOrchestrator = SetupOrchestrator(
        downloader: MockDownloader(),
        runner: succeedingRunner,
        inspector: MockSystemInspector(base: WrapperInspector(homeDirectory: tempRoot)),
        cacheDirectory: cacheDir
    )

    let updated = try await succeedingOrchestrator.updateEngine(
        to: newEngine,
        in: wrapperURL,
        onProgress: { _, _ in },
        onLog: { _, _ in }
    )
    #expect(succeedingRunner.invocations.contains { $0.arguments == ["WSS-wineserverkill"] })
    #expect(updated.wineVersion == "wine sikarugir 11.0 (revision 2)")
    #expect(try String(contentsOf: paths.systemRegistryURL, encoding: .utf8) == "user-save")
}

@Test
func orchestratorResetsManagedWrapperAndCache() throws {
    let tempRoot = try makeTempDirectory(prefix: "petitmac-orch-reset")
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    let wrapperURL = tempRoot.appendingPathComponent("PetitPlanet.app", isDirectory: true)
    let cacheDir = tempRoot.appendingPathComponent("Cache", isDirectory: true)
    try FileManager.default.createDirectory(at: wrapperURL, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)

    let orchestrator = SetupOrchestrator(cacheDirectory: cacheDir)
    try orchestrator.resetManagedInstallation(at: wrapperURL)

    #expect(!FileManager.default.fileExists(atPath: wrapperURL.path))
    #expect(!FileManager.default.fileExists(atPath: cacheDir.path))
}

// MARK: - Test Doubles & Helpers

private func makeTempDirectory(prefix: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(
        "\(prefix)-\(UUID().uuidString)",
        isDirectory: true
    )
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func seedPartialWrapperWithoutPrefix(at wrapperURL: URL) throws {
    let paths = WrapperPaths(wrapperURL: wrapperURL)
    let fm = FileManager.default
    try fm.createDirectory(
        at: paths.sikarugirExecutableURL.deletingLastPathComponent(),
        withIntermediateDirectories: true)
    try fm.createDirectory(at: paths.wineURL, withIntermediateDirectories: true)
    try Data("#!/bin/sh\n".utf8).write(to: paths.sikarugirExecutableURL)
    try fm.setAttributes(
        [.posixPermissions: 0o755], ofItemAtPath: paths.sikarugirExecutableURL.path)
    try Data("11.0_1".utf8).write(to: paths.wineVersionURL)

    let plist: [String: Any] = [
        "CFBundleName": "PetitPlanet",
        "CFBundleIdentifier": "dev.petitmac.PetitPlanet",
        "Program Name and Path": "/nothing.exe",
    ]
    let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    try data.write(to: paths.infoPlistURL)
}

private func simulateToolExecution(
    executable: URL,
    arguments: [String],
    wrapperURL: URL,
    shouldInstallHoYoPlay: Bool
) throws -> CommandResult {
    let fm = FileManager.default
    let paths = WrapperPaths(wrapperURL: wrapperURL)

    if executable.lastPathComponent == "tar",
        let archiveIndex = arguments.firstIndex(of: "-xJf"),
        let destIndex = arguments.firstIndex(of: "-C"),
        archiveIndex + 1 < arguments.count,
        destIndex + 1 < arguments.count
    {
        let archiveName = URL(fileURLWithPath: arguments[archiveIndex + 1]).lastPathComponent
        let dest = URL(fileURLWithPath: arguments[destIndex + 1])

        if archiveName.contains("Template") {
            let templateApp = dest.appendingPathComponent("Template-1.0.29.app", isDirectory: true)
            let templatePaths = WrapperPaths(wrapperURL: templateApp)
            try fm.createDirectory(
                at: templatePaths.sikarugirExecutableURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try fm.createDirectory(
                at: templatePaths.sharedSupportURL, withIntermediateDirectories: true)
            try Data("#!/bin/sh\n".utf8).write(to: templatePaths.sikarugirExecutableURL)
            try fm.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: templatePaths.sikarugirExecutableURL.path
            )
            let plist: [String: Any] = ["CFBundleName": "Template"]
            let data = try PropertyListSerialization.data(
                fromPropertyList: plist,
                format: .xml,
                options: 0
            )
            try data.write(to: templatePaths.infoPlistURL)
        } else {
            let wineBundle = dest.appendingPathComponent("wswine.bundle", isDirectory: true)
            try fm.createDirectory(at: wineBundle, withIntermediateDirectories: true)
            try Data("wine sikarugir 11.0 (revision 1)\n".utf8).write(
                to: wineBundle.appendingPathComponent("version")
            )
        }
        return CommandResult(exitCode: 0, output: "")
    }

    if executable.lastPathComponent == "Sikarugir", let verb = arguments.first {
        switch verb {
        case "WSS-wineprefixcreate":
            try fm.createDirectory(
                at: paths.vcRuntimeDLLURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data("reg".utf8).write(to: paths.systemRegistryURL)
            let userReg = """
                WINE REGISTRY Version 2

                [Software\\\\Wine\\\\Fonts]
                "LogPixels"=dword:00000060

                [Software\\\\Wine\\\\Mac Driver]
                "LeftCommandIsCtrl"="Y"
                """
            try userReg.write(to: paths.userRegistryURL, atomically: true, encoding: .utf8)
            // Mirror Wine 11's fresh prefix builtin stub so orchestrator tests cover vcrun2022.
            var builtinStub = Data([0x4D, 0x5A])
            builtinStub.append(Data("Wine builtin DLL".utf8))
            try builtinStub.write(to: paths.vcRuntimeDLLURL)
        case "WSS-winetricks":
            try fm.createDirectory(
                at: paths.vcRuntimeDLLURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data("MZ-native-vcruntime140".utf8).write(to: paths.vcRuntimeDLLURL)
        case "WSS-installer":
            if shouldInstallHoYoPlay {
                let launcherURL = paths.driveCFileURL(
                    relativeProgramPath: "/Program Files/HoYoPlay/launcher.exe"
                )
                try fm.createDirectory(
                    at: launcherURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try Data([0x4D, 0x5A]).write(to: launcherURL)
            }
        default:
            break
        }
    }

    return CommandResult(exitCode: 0, output: "")
}

@Test
func orchestratorLogsWarningWhenRunningInVirtualMachine() async throws {
    let tempRoot = try makeTempDirectory(prefix: "petitmac-orch-vm")
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    let wrapperURL = tempRoot.appendingPathComponent("PetitPlanet.app", isDirectory: true)
    let cacheDir = tempRoot.appendingPathComponent("Cache", isDirectory: true)

    let downloader = MockDownloader(
        artifactError: DownloadError.invalidHTTPResponse(statusCode: 500)
    )
    let runner = MockCommandRunner { _, _ in CommandResult(exitCode: 0, output: "") }
    let orchestrator = SetupOrchestrator(
        configuration: .defaultConfiguration,
        downloader: downloader,
        runner: runner,
        inspector: MockSystemInspector(
            base: WrapperInspector(homeDirectory: tempRoot),
            isVirtualMachine: true
        ),
        cacheDirectory: cacheDir
    )

    let logs = ThreadSafeList<(LogEntry.Level, String)>()
    let callbacks = SetupCallbacks(
        onStepUpdate: { _, _ in },
        onLog: { level, message in logs.append((level, message)) }
    )

    await #expect(throws: DownloadError.self) {
        _ = try await orchestrator.prepareWrapper(at: wrapperURL, callbacks: callbacks)
    }

    #expect(
        logs.snapshot().contains { level, message in
            level == .warning && message.lowercased().contains("virtual machine")
        }
    )
}

private struct MockSystemInspector: WrapperInspecting {
    let base: WrapperInspector
    var isVirtualMachine: Bool = false

    func inspectSystem() -> SystemStatus {
        SystemStatus(
            isAppleSilicon: true,
            macOSVersion: "15.2.0",
            isMacOSSupported: true,
            isRosettaInstalled: true,
            isVirtualMachine: isVirtualMachine
        )
    }

    func inspectWrapper(at wrapperURL: URL) -> WrapperInspection {
        base.inspectWrapper(at: wrapperURL)
    }

    func inspectManagedWrapper(wrapperName: String) -> WrapperInspection {
        base.inspectManagedWrapper(wrapperName: wrapperName)
    }

    func detectInstallerInDownloads(downloadsDirectory: URL?) -> URL? {
        base.detectInstallerInDownloads(downloadsDirectory: downloadsDirectory)
    }
}

private final class MockDownloader: ArtifactDownloading, @unchecked Sendable {
    private let lock = NSLock()
    private var _downloadedArtifacts: [String] = []
    private let artifactError: Error?
    private let executableResult: Result<Data, Error>

    var downloadedArtifacts: [String] {
        lock.withLock { _downloadedArtifacts }
    }

    init(
        artifactError: Error? = nil,
        executableResult: Result<Data, Error> = .success(Data([0x4D, 0x5A]))
    ) {
        self.artifactError = artifactError
        self.executableResult = executableResult
    }

    func download(
        artifact: UpstreamArtifact,
        to destinationURL: URL,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> URL {
        lock.withLock { _downloadedArtifacts.append(artifact.name) }
        if let artifactError {
            throw artifactError
        }
        try FileManager.default.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("mock-\(artifact.name)".utf8).write(to: destinationURL)
        onProgress(
            DownloadProgress(
                bytesReceived: artifact.expectedByteCount,
                totalBytes: artifact.expectedByteCount,
                bytesPerSecond: 1_000_000
            )
        )
        return destinationURL
    }

    func downloadLatestExecutable(
        from url: URL,
        to destinationURL: URL,
        expectedByteCount: Int64,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> URL {
        switch executableResult {
        case .success(let data):
            try FileManager.default.createDirectory(
                at: destinationURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: destinationURL)
            onProgress(
                DownloadProgress(
                    bytesReceived: expectedByteCount,
                    totalBytes: expectedByteCount,
                    bytesPerSecond: 1_000_000
                )
            )
            return destinationURL
        case .failure(let error):
            throw error
        }
    }
}

private final class MockCommandRunner: CommandRunning, @unchecked Sendable {
    struct Invocation: Sendable {
        let executable: URL
        let arguments: [String]
    }

    private let lock = NSLock()
    private var _invocations: [Invocation] = []
    private let handler: @Sendable (URL, [String]) throws -> CommandResult

    var invocations: [Invocation] {
        lock.withLock { _invocations }
    }

    init(handler: @escaping @Sendable (URL, [String]) throws -> CommandResult) {
        self.handler = handler
    }

    func run(
        executableURL: URL,
        arguments: [String],
        currentDirectoryURL: URL?,
        onOutputLine: (@Sendable (String) -> Void)?
    ) async throws -> CommandResult {
        lock.withLock {
            _invocations.append(Invocation(executable: executableURL, arguments: arguments))
        }
        return try handler(executableURL, arguments)
    }
}

private final class ThreadSafeList<Element>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Element] = []

    func append(_ element: Element) {
        lock.withLock { items.append(element) }
    }

    func snapshot() -> [Element] {
        lock.withLock { items }
    }
}

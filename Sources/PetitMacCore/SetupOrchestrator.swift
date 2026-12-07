import Foundation

public enum OrchestratorError: LocalizedError {
    case unsupportedMacOS(String)
    case rosettaMissing
    case extractedTemplateMissing
    case extractedEngineMissing
    case sikarugirExecutableMissing(URL)
    case invalidWindowsInstaller
    case hoyoPlayNotInstalledAfterSetup

    public var errorDescription: String? {
        switch self {
        case .unsupportedMacOS(let version):
            "macOS 14.6 or later is required (detected: \(version))."
        case .rosettaMissing:
            "Rosetta 2 is required on Apple Silicon. Click \"Install Rosetta 2\" to continue."
        case .extractedTemplateMissing:
            "Could not find Template-.app bundle after extraction."
        case .extractedEngineMissing:
            "Could not find wswine.bundle after engine extraction."
        case .sikarugirExecutableMissing(let url):
            "Sikarugir executable not found in wrapper: \(url.path)"
        case .invalidWindowsInstaller:
            "Selected file is not a valid Windows installer (.exe)."
        case .hoyoPlayNotInstalledAfterSetup:
            "HoYoPlay was not detected inside the Windows prefix after the installer closed."
        }
    }
}

public struct SetupCallbacks: Sendable {
    public let onStepUpdate: @Sendable (SetupStepID, StepStatus) -> Void
    public let onLog: @Sendable (LogEntry.Level, String) -> Void

    public init(
        onStepUpdate: @escaping @Sendable (SetupStepID, StepStatus) -> Void,
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) {
        self.onStepUpdate = onStepUpdate
        self.onLog = onLog
    }
}

public struct SetupOrchestrator: Sendable {
    public let configuration: LauncherConfiguration
    private let downloader: any ArtifactDownloading
    private let runner: any CommandRunning
    private let inspector: any WrapperInspecting
    private let cacheDirectory: URL

    public init(
        configuration: LauncherConfiguration = .defaultConfiguration,
        downloader: any ArtifactDownloading = URLSessionArtifactDownloader(),
        runner: any CommandRunning = ProcessCommandRunner(),
        inspector: any WrapperInspecting = WrapperInspector(),
        cacheDirectory: URL = LauncherConfiguration.cacheDirectoryURL()
    ) {
        self.configuration = configuration
        self.downloader = downloader
        self.runner = runner
        self.inspector = inspector
        self.cacheDirectory = cacheDirectory
    }

    public func installRosetta(onLog: @escaping @Sendable (LogEntry.Level, String) -> Void)
        async throws
    {
        onLog(.command, "softwareupdate --install-rosetta --agree-to-license")
        let result = try await runner.run(
            executableURL: URL(fileURLWithPath: "/usr/sbin/softwareupdate"),
            arguments: ["--install-rosetta", "--agree-to-license"],
            currentDirectoryURL: nil
        ) { line in
            onLog(.info, line)
        }
        guard result.exitCode == 0 else {
            throw CommandError.nonZeroExit(
                executable: "softwareupdate",
                exitCode: result.exitCode,
                tailOutput: lastLines(result.output)
            )
        }
    }

    public func prepareWrapper(
        at wrapperURL: URL,
        forceRebuild: Bool = false,
        callbacks: SetupCallbacks
    ) async throws -> WrapperInspection {
        try await runStep(.systemCheck, callbacks: callbacks) {
            callbacks.onStepUpdate(
                .systemCheck,
                .inProgress(progress: 0.3, detail: "Checking Mac…")
            )
            let system = inspector.inspectSystem()
            guard system.isMacOSSupported else {
                throw OrchestratorError.unsupportedMacOS(system.macOSVersion)
            }
            guard system.isRosettaInstalled else {
                throw OrchestratorError.rosettaMissing
            }
            let archLabel = system.isAppleSilicon ? "Apple Silicon · Rosetta 2" : "Intel"
            callbacks.onStepUpdate(
                .systemCheck,
                .completed(detail: "macOS \(system.macOSVersion) · \(archLabel)")
            )
            callbacks.onLog(
                .info,
                "System verified: macOS \(system.macOSVersion) (\(archLabel))"
            )
            if system.isVirtualMachine {
                callbacks.onLog(
                    .warning,
                    "Virtual machine detected: macOS VMs lack full Metal/DXMT GPU support, so HoYoPlay and Petit Planet may fail to launch."
                )
            }
        }

        let currentInspection = inspector.inspectWrapper(at: wrapperURL)
        let needsBundleAssembly =
            forceRebuild || !currentInspection.exists || currentInspection.wineVersion == nil
        let needsPrefixInit = needsBundleAssembly || !currentInspection.hasPrefix

        let templateArchiveURL = cacheDirectory.appendingPathComponent(
            configuration.templateArtifact.name
        )
        let engineArchiveURL = cacheDirectory.appendingPathComponent(
            configuration.engineArtifact.name
        )

        if needsBundleAssembly {
            try await runStep(.downloadTemplate, callbacks: callbacks) {
                callbacks.onStepUpdate(
                    .downloadTemplate,
                    .inProgress(progress: 0, detail: "Connecting to GitHub Releases…")
                )
                callbacks.onLog(.info, "Downloading \(configuration.templateArtifact.name)…")
                _ = try await downloader.download(
                    artifact: configuration.templateArtifact,
                    to: templateArchiveURL
                ) { progress in
                    callbacks.onStepUpdate(
                        .downloadTemplate,
                        .inProgress(
                            progress: progress.fractionCompleted,
                            detail: progress.formattedSummary
                        )
                    )
                }
                callbacks.onStepUpdate(
                    .downloadTemplate,
                    .completed(
                        detail: "v\(configuration.templateArtifact.version) · SHA-256 verified"
                    )
                )
            }

            try await runStep(.downloadEngine, callbacks: callbacks) {
                callbacks.onStepUpdate(
                    .downloadEngine,
                    .inProgress(progress: 0, detail: "Connecting to GitHub Releases…")
                )
                callbacks.onLog(.info, "Downloading \(configuration.engineArtifact.name)…")
                _ = try await downloader.download(
                    artifact: configuration.engineArtifact,
                    to: engineArchiveURL
                ) { progress in
                    callbacks.onStepUpdate(
                        .downloadEngine,
                        .inProgress(
                            progress: progress.fractionCompleted,
                            detail: progress.formattedSummary
                        )
                    )
                }
                callbacks.onStepUpdate(
                    .downloadEngine,
                    .completed(
                        detail: "Wine \(configuration.engineArtifact.version) · SHA-256 verified"
                    )
                )
            }

            try await runStep(.assembleWrapper, callbacks: callbacks) {
                try await assembleWrapperBundle(
                    wrapperURL: wrapperURL,
                    templateArchiveURL: templateArchiveURL,
                    engineArchiveURL: engineArchiveURL,
                    callbacks: callbacks
                )
            }
        } else {
            callbacks.onStepUpdate(
                .downloadTemplate,
                .completed(detail: "Already present in wrapper")
            )
            callbacks.onStepUpdate(
                .downloadEngine,
                .completed(detail: currentInspection.wineVersion ?? "Wine 11 ready")
            )

            if needsPrefixInit {
                try await runStep(.assembleWrapper, callbacks: callbacks) {
                    try await initializeWinePrefix(at: wrapperURL, callbacks: callbacks)
                    callbacks.onStepUpdate(
                        .assembleWrapper,
                        .completed(detail: "Windows 10 prefix · DXMT + MSync ready")
                    )
                }
            } else {
                callbacks.onStepUpdate(
                    .assembleWrapper,
                    .completed(detail: "Windows 10 prefix already configured")
                )
            }
        }

        let afterAssembly = inspector.inspectWrapper(at: wrapperURL)
        if !afterAssembly.hasVCRuntime {
            try await runStep(.installVCRuntime, callbacks: callbacks) {
                try await installVCRuntime(in: wrapperURL, callbacks: callbacks)
            }
        } else {
            callbacks.onStepUpdate(
                .installVCRuntime,
                .completed(detail: "vcruntime140.dll already installed")
            )
        }

        let updatedInspection = inspector.inspectWrapper(at: wrapperURL)
        if updatedInspection.hasHoYoPlay {
            try configureLauncherPlist(
                at: wrapperURL,
                detectedLauncherPath: updatedInspection.detectedLauncherPath
            )
            callbacks.onStepUpdate(
                .installHoYoPlay,
                .completed(detail: "HoYoPlay detected and linked")
            )
            return inspector.inspectWrapper(at: wrapperURL)
        }

        let installerURL = cacheDirectory.appendingPathComponent("PetitPlanet_HoYoPlay_latest.exe")
        do {
            callbacks.onStepUpdate(
                .installHoYoPlay,
                .inProgress(progress: 0, detail: "Downloading latest official HoYoPlay…")
            )
            callbacks.onLog(
                .info,
                "Downloading latest official HoYoPlay installer (Petit Planet)…"
            )
            _ = try await downloader.downloadLatestExecutable(
                from: configuration.hoyoPlayInstallerURL,
                to: installerURL,
                expectedByteCount: 230_000_000
            ) { progress in
                callbacks.onStepUpdate(
                    .installHoYoPlay,
                    .inProgress(
                        progress: progress.fractionCompleted * 0.75,
                        detail: progress.formattedSummary
                    )
                )
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as DownloadError where error.isCancelled {
            throw error
        } catch {
            callbacks.onLog(
                .warning,
                "Automatic HoYoPlay download unavailable (\(error.localizedDescription)) — falling back to manual mode."
            )
            callbacks.onStepUpdate(
                .installHoYoPlay,
                .waitingForUser(
                    detail: "Download or select the official HoYoPlay installer (.exe)"
                )
            )
            return updatedInspection
        }

        defer { try? FileManager.default.removeItem(at: installerURL) }
        return try await runHoYoPlayInstaller(
            installerURL: installerURL,
            in: wrapperURL,
            callbacks: callbacks
        )
    }

    public func runHoYoPlayInstaller(
        installerURL: URL,
        in wrapperURL: URL,
        callbacks: SetupCallbacks
    ) async throws -> WrapperInspection {
        try await runStep(.installHoYoPlay, callbacks: callbacks) {
            guard ExecutableValidator.isValidWindowsExecutable(at: installerURL) else {
                throw OrchestratorError.invalidWindowsInstaller
            }

            let executable = WrapperPaths(wrapperURL: wrapperURL).sikarugirExecutableURL
            guard FileManager.default.fileExists(atPath: executable.path) else {
                throw OrchestratorError.sikarugirExecutableMissing(executable)
            }

            callbacks.onStepUpdate(
                .installHoYoPlay,
                .inProgress(
                    progress: 0.85,
                    detail: "HoYoPlay window open — complete setup then close the launcher"
                )
            )
            callbacks.onLog(.command, "Sikarugir WSS-installer \(installerURL.lastPathComponent)")

            let result = try await runner.run(
                executableURL: executable,
                arguments: ["WSS-installer", installerURL.path],
                currentDirectoryURL: nil
            ) { line in
                callbacks.onLog(.info, line)
            }

            guard result.exitCode == 0 else {
                throw CommandError.nonZeroExit(
                    executable: "Sikarugir WSS-installer",
                    exitCode: result.exitCode,
                    tailOutput: lastLines(result.output)
                )
            }

            let inspection = inspector.inspectWrapper(at: wrapperURL)
            guard inspection.hasHoYoPlay else {
                throw OrchestratorError.hoyoPlayNotInstalledAfterSetup
            }

            let launcherPath =
                inspection.detectedLauncherPath ?? configuration.launcherExecutablePath
            try configureLauncherPlist(at: wrapperURL, detectedLauncherPath: launcherPath)
            callbacks.onStepUpdate(
                .installHoYoPlay,
                .completed(detail: "HoYoPlay installed and linked to \(configuration.wrapperName)")
            )
            callbacks.onLog(.info, "Info.plist updated to \(launcherPath)")
            return inspector.inspectWrapper(at: wrapperURL)
        }
    }

    public func launchGame(
        at wrapperURL: URL,
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) async throws {
        let executable = WrapperPaths(wrapperURL: wrapperURL).sikarugirExecutableURL
        guard FileManager.default.fileExists(atPath: executable.path) else {
            throw OrchestratorError.sikarugirExecutableMissing(executable)
        }

        let programPath =
            (try? WrapperPlistManager.readSettings(wrapperURL: wrapperURL))?.programPath
            ?? configuration.launcherExecutablePath
        let launcherExe = WineRegistryManager.launcherExecutableName(from: programPath)
        do {
            try WineRegistryManager.ensureDisplayDefaults(
                defaultRetinaMode: configuration.enableRetinaMode,
                launcherExecutableName: launcherExe,
                to: wrapperURL
            )
        } catch {
            onLog(
                .warning,
                "Could not update Wine display settings: \(error.localizedDescription)"
            )
        }

        onLog(.command, "Launching \(wrapperURL.lastPathComponent) (DXMT + MSync)")
        let result = try await runner.run(
            executableURL: executable,
            arguments: [],
            currentDirectoryURL: nil
        ) { line in
            onLog(.info, line)
        }

        if result.exitCode != 0 {
            throw CommandError.nonZeroExit(
                executable: "Sikarugir",
                exitCode: result.exitCode,
                tailOutput: lastLines(result.output)
            )
        }
    }

    public func stopGame(
        at wrapperURL: URL,
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) async {
        let executable = WrapperPaths(wrapperURL: wrapperURL).sikarugirExecutableURL
        guard FileManager.default.fileExists(atPath: executable.path) else { return }
        onLog(.command, "Sikarugir WSS-wineserverkill")
        _ = try? await runner.run(
            executableURL: executable,
            arguments: ["WSS-wineserverkill"],
            currentDirectoryURL: nil
        ) { line in
            onLog(.info, line)
        }
    }

    public func updateEngine(
        to artifact: UpstreamArtifact,
        in wrapperURL: URL,
        onProgress: @escaping @Sendable (Double, String) -> Void,
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) async throws -> WrapperInspection {
        let archiveURL = cacheDirectory.appendingPathComponent(artifact.name)
        onProgress(0.05, "Downloading \(artifact.name)…")
        onLog(.info, "Updating engine to \(artifact.name)…")

        _ = try await downloader.download(artifact: artifact, to: archiveURL) { progress in
            onProgress(progress.fractionCompleted * 0.75, progress.formattedSummary)
        }

        let fileManager = FileManager.default
        let stagingDir = fileManager.temporaryDirectory.appendingPathComponent(
            "petitmac-engine-update-\(UUID().uuidString)",
            isDirectory: true
        )
        try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: stagingDir) }

        onProgress(0.82, "Extracting Wine + DXMT engine…")
        let callbacks = SetupCallbacks(onStepUpdate: { _, _ in }, onLog: onLog)
        try await extractTarXZ(archiveURL: archiveURL, to: stagingDir, callbacks: callbacks)

        let extractedWineURL = stagingDir.appendingPathComponent("wswine.bundle", isDirectory: true)
        guard fileManager.fileExists(atPath: extractedWineURL.path) else {
            throw OrchestratorError.extractedEngineMissing
        }

        onProgress(0.88, "Stopping background Wine processes…")
        await stopGame(at: wrapperURL, onLog: onLog)

        onProgress(0.92, "Replacing engine (prefix and game preserved)…")
        let destinationWineURL = WrapperPaths(wrapperURL: wrapperURL).wineURL
        try Self.replaceDirectorySafely(at: destinationWineURL, with: extractedWineURL)

        onProgress(1.0, "Engine updated to \(artifact.version)")
        onLog(.info, "Wine engine updated to \(artifact.version) without modifying the prefix.")
        return inspector.inspectWrapper(at: wrapperURL)
    }

    public func updateWrapperSettings(
        at wrapperURL: URL,
        enableMetalHUD: Bool,
        enableMSync: Bool,
        enableRetinaMode: Bool = true
    ) throws -> WrapperInspection {
        var settings = try WrapperPlistManager.readSettings(wrapperURL: wrapperURL)
        settings.enableMetalHUD = enableMetalHUD
        settings.enableMSync = enableMSync
        settings.enableRetinaMode = enableRetinaMode
        try WrapperPlistManager.applySettings(settings, to: wrapperURL)

        let paths = WrapperPaths(wrapperURL: wrapperURL)
        if FileManager.default.fileExists(atPath: paths.userRegistryURL.path) {
            let launcherExe = WineRegistryManager.launcherExecutableName(from: settings.programPath)
            try WineRegistryManager.applyDisplaySettings(
                WineDisplaySettings(
                    enableRetinaMode: enableRetinaMode,
                    hideLauncherTitleBar: true
                ),
                launcherExecutableName: launcherExe,
                to: wrapperURL
            )
        }
        return inspector.inspectWrapper(at: wrapperURL)
    }

    public func resetManagedInstallation(at wrapperURL: URL) throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: wrapperURL.path) {
            try fileManager.removeItem(at: wrapperURL)
        }
        if fileManager.fileExists(atPath: cacheDirectory.path) {
            try fileManager.removeItem(at: cacheDirectory)
        }
    }

    private func assembleWrapperBundle(
        wrapperURL: URL,
        templateArchiveURL: URL,
        engineArchiveURL: URL,
        callbacks: SetupCallbacks
    ) async throws {
        let fileManager = FileManager.default
        let stagingDir = fileManager.temporaryDirectory.appendingPathComponent(
            "petitmac-staging-\(UUID().uuidString)",
            isDirectory: true
        )
        try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: stagingDir) }

        callbacks.onStepUpdate(
            .assembleWrapper,
            .inProgress(progress: 0.2, detail: "Extracting Sikarugir template…")
        )
        try await extractTarXZ(archiveURL: templateArchiveURL, to: stagingDir, callbacks: callbacks)

        let extractedItems = try fileManager.contentsOfDirectory(
            at: stagingDir,
            includingPropertiesForKeys: nil
        )
        guard let templateApp = extractedItems.first(where: { $0.pathExtension == "app" }) else {
            throw OrchestratorError.extractedTemplateMissing
        }

        let engineStagingDir = stagingDir.appendingPathComponent("engine", isDirectory: true)
        try fileManager.createDirectory(at: engineStagingDir, withIntermediateDirectories: true)

        callbacks.onStepUpdate(
            .assembleWrapper,
            .inProgress(progress: 0.45, detail: "Extracting Wine 11 + DXMT…")
        )
        try await extractTarXZ(
            archiveURL: engineArchiveURL,
            to: engineStagingDir,
            callbacks: callbacks
        )

        let wineBundleURL = engineStagingDir.appendingPathComponent(
            "wswine.bundle",
            isDirectory: true
        )
        guard fileManager.fileExists(atPath: wineBundleURL.path) else {
            throw OrchestratorError.extractedEngineMissing
        }

        let parentDir = wrapperURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)

        callbacks.onStepUpdate(
            .assembleWrapper,
            .inProgress(
                progress: 0.65,
                detail: "Assembling \(wrapperURL.lastPathComponent) bundle…"
            )
        )
        try Self.replaceDirectorySafely(at: wrapperURL, with: templateApp)

        let paths = WrapperPaths(wrapperURL: wrapperURL)
        try Self.replaceDirectorySafely(at: paths.wineURL, with: wineBundleURL)

        try WrapperPlistManager.applySettings(
            WrapperSettings(
                bundleName: configuration.bundleName,
                bundleIdentifier: configuration.bundleIdentifier,
                programPath: "/nothing.exe",
                enableMetalHUD: configuration.enableMetalHUD,
                enableMSync: configuration.enableMSync
            ),
            to: wrapperURL
        )

        try await initializeWinePrefix(at: wrapperURL, callbacks: callbacks)

        callbacks.onStepUpdate(
            .assembleWrapper,
            .completed(detail: "Windows 10 prefix · DXMT + MSync ready")
        )
    }

    private func initializeWinePrefix(
        at wrapperURL: URL,
        callbacks: SetupCallbacks
    ) async throws {
        callbacks.onStepUpdate(
            .assembleWrapper,
            .inProgress(progress: 0.85, detail: "Initializing Windows 10 prefix…")
        )
        let executable = WrapperPaths(wrapperURL: wrapperURL).sikarugirExecutableURL
        guard FileManager.default.fileExists(atPath: executable.path) else {
            throw OrchestratorError.sikarugirExecutableMissing(executable)
        }
        callbacks.onLog(.command, "Sikarugir WSS-wineprefixcreate")
        let prefixResult = try await runner.run(
            executableURL: executable,
            arguments: ["WSS-wineprefixcreate"],
            currentDirectoryURL: nil
        ) { line in
            callbacks.onLog(.info, line)
        }
        guard prefixResult.exitCode == 0 else {
            throw CommandError.nonZeroExit(
                executable: "Sikarugir WSS-wineprefixcreate",
                exitCode: prefixResult.exitCode,
                tailOutput: lastLines(prefixResult.output)
            )
        }

        let launcherExe = WineRegistryManager.launcherExecutableName(
            from: configuration.launcherExecutablePath
        )
        try WineRegistryManager.ensureDisplayDefaults(
            defaultRetinaMode: configuration.enableRetinaMode,
            launcherExecutableName: launcherExe,
            to: wrapperURL
        )
    }

    private func installVCRuntime(
        in wrapperURL: URL,
        callbacks: SetupCallbacks
    ) async throws {
        try await ensureWinetricksScript(in: wrapperURL, callbacks: callbacks)

        let executable = WrapperPaths(wrapperURL: wrapperURL).sikarugirExecutableURL
        guard FileManager.default.fileExists(atPath: executable.path) else {
            throw OrchestratorError.sikarugirExecutableMissing(executable)
        }

        callbacks.onStepUpdate(
            .installVCRuntime,
            .inProgress(progress: 0.35, detail: "Silently installing vcrun2022…")
        )
        callbacks.onLog(.command, "Sikarugir WSS-winetricks vcrun2022")

        let result = try await runner.run(
            executableURL: executable,
            arguments: ["WSS-winetricks", "vcrun2022"],
            currentDirectoryURL: nil
        ) { line in
            callbacks.onLog(.info, line)
        }
        guard result.exitCode == 0 else {
            throw CommandError.nonZeroExit(
                executable: "Sikarugir WSS-winetricks",
                exitCode: result.exitCode,
                tailOutput: lastLines(result.output)
            )
        }

        callbacks.onStepUpdate(
            .installVCRuntime,
            .completed(detail: "Visual C++ 2022 installed")
        )
    }

    private func ensureWinetricksScript(
        in wrapperURL: URL,
        callbacks: SetupCallbacks
    ) async throws {
        let paths = WrapperPaths(wrapperURL: wrapperURL)
        let scriptURL = paths.winetricksURL
        let fileManager = FileManager.default
        let artifact = configuration.winetricksArtifact

        if fileManager.isExecutableFile(atPath: scriptURL.path),
            (try? ChecksumVerifier.verify(fileURL: scriptURL, expectedSHA256: artifact.sha256))
                != nil
        {
            return
        }

        callbacks.onStepUpdate(
            .installVCRuntime,
            .inProgress(progress: 0.15, detail: "Fetching verified winetricks…")
        )
        callbacks.onLog(.info, "Downloading pinned winetricks (\(artifact.version))…")

        let cachedScriptURL = cacheDirectory.appendingPathComponent(artifact.name)
        _ = try await downloader.download(artifact: artifact, to: cachedScriptURL) { _ in }

        try fileManager.createDirectory(
            at: paths.sharedSupportURL,
            withIntermediateDirectories: true
        )
        if fileManager.fileExists(atPath: scriptURL.path) {
            try fileManager.removeItem(at: scriptURL)
        }
        try fileManager.copyItem(at: cachedScriptURL, to: scriptURL)
        try fileManager.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: scriptURL.path
        )
    }

    private func configureLauncherPlist(at wrapperURL: URL, detectedLauncherPath: String?) throws {
        var settings =
            (try? WrapperPlistManager.readSettings(wrapperURL: wrapperURL))
            ?? WrapperSettings(
                bundleName: configuration.bundleName,
                bundleIdentifier: configuration.bundleIdentifier,
                enableMetalHUD: configuration.enableMetalHUD,
                enableMSync: configuration.enableMSync
            )
        settings.programPath = detectedLauncherPath ?? configuration.launcherExecutablePath
        try WrapperPlistManager.applySettings(settings, to: wrapperURL)
        let launcherExe = WineRegistryManager.launcherExecutableName(from: settings.programPath)
        try? WineRegistryManager.ensureDisplayDefaults(
            defaultRetinaMode: configuration.enableRetinaMode,
            launcherExecutableName: launcherExe,
            to: wrapperURL
        )
    }

    private func extractTarXZ(
        archiveURL: URL,
        to destinationDir: URL,
        callbacks: SetupCallbacks
    ) async throws {
        callbacks.onLog(.command, "tar -xJf \(archiveURL.lastPathComponent)")
        let result = try await runner.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/tar"),
            arguments: ["-xJf", archiveURL.path, "-C", destinationDir.path],
            currentDirectoryURL: nil
        ) { line in
            callbacks.onLog(.info, line)
        }
        guard result.exitCode == 0 else {
            throw CommandError.nonZeroExit(
                executable: "tar",
                exitCode: result.exitCode,
                tailOutput: lastLines(result.output)
            )
        }
    }

    private func runStep<T>(
        _ stepID: SetupStepID,
        callbacks: SetupCallbacks,
        operation: () async throws -> T
    ) async throws -> T {
        do {
            return try await operation()
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as DownloadError where error.isCancelled {
            throw error
        } catch {
            callbacks.onStepUpdate(stepID, .failed(message: error.localizedDescription))
            throw error
        }
    }

    private static func replaceDirectorySafely(at destinationURL: URL, with sourceURL: URL) throws {
        let fileManager = FileManager.default
        let hadExisting = fileManager.fileExists(atPath: destinationURL.path)
        let backupURL = destinationURL.deletingLastPathComponent().appendingPathComponent(
            ".\(destinationURL.lastPathComponent).backup-\(UUID().uuidString)",
            isDirectory: true
        )

        if hadExisting {
            try fileManager.moveItem(at: destinationURL, to: backupURL)
        }

        do {
            try fileManager.moveItem(at: sourceURL, to: destinationURL)
            if hadExisting {
                try? fileManager.removeItem(at: backupURL)
            }
        } catch {
            if hadExisting, fileManager.fileExists(atPath: backupURL.path) {
                try? fileManager.removeItem(at: destinationURL)
                try? fileManager.moveItem(at: backupURL, to: destinationURL)
            }
            throw error
        }
    }

    private func lastLines(_ output: String) -> String {
        output
            .split(separator: "\n")
            .suffix(3)
            .joined(separator: " | ")
    }
}

import Foundation

public enum OrchestratorError: LocalizedError {
    case unsupportedMacOS(String)
    case rosettaMissing
    case extractedTemplateMissing
    case extractedEngineMissing
    case sikarugirExecutableMissing(URL)
    case hoyoPlayNotInstalledAfterSetup

    public var errorDescription: String? {
        switch self {
        case .unsupportedMacOS(let version):
            "macOS 14.6 ou supérieur est requis (version détectée : \(version))."
        case .rosettaMissing:
            "Rosetta 2 est requis sur Apple Silicon. Clique sur « Installer Rosetta 2 » pour continuer."
        case .extractedTemplateMissing:
            "Impossible de trouver le bundle Template-.app après l'extraction."
        case .extractedEngineMissing:
            "Impossible de trouver wswine.bundle après l'extraction du moteur."
        case .sikarugirExecutableMissing(let url):
            "Exécutable Sikarugir introuvable dans le wrapper : \(url.path)"
        case .hoyoPlayNotInstalledAfterSetup:
            "HoYoPlay n'a pas été détecté dans C:\\Program Files\\HoYoPlay après la fermeture de l'installeur."
        }
    }
}

public struct SetupCallbacks: Sendable {
    public let onStepUpdate: @Sendable (SetupStepID, StepStatus) -> Void
    public let onDownloadProgress: @Sendable (SetupStepID, DownloadProgress) -> Void
    public let onLog: @Sendable (LogEntry.Level, String) -> Void

    public init(
        onStepUpdate: @escaping @Sendable (SetupStepID, StepStatus) -> Void,
        onDownloadProgress: @escaping @Sendable (SetupStepID, DownloadProgress) -> Void,
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) {
        self.onStepUpdate = onStepUpdate
        self.onDownloadProgress = onDownloadProgress
        self.onLog = onLog
    }
}

public struct SetupOrchestrator: Sendable {
    public let configuration: LauncherConfiguration
    private let downloader: any ArtifactDownloading
    private let runner: any CommandRunning
    private let inspector: WrapperInspector
    private let cacheDirectory: URL

    public init(
        configuration: LauncherConfiguration = .defaultConfiguration,
        downloader: any ArtifactDownloading = URLSessionArtifactDownloader(),
        runner: any CommandRunning = ProcessCommandRunner(),
        inspector: WrapperInspector = WrapperInspector(),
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
        callbacks.onStepUpdate(.systemCheck, .inProgress(progress: 0.3, detail: "Analyse du Mac…"))
        let system = inspector.inspectSystem()
        guard system.isMacOSSupported else {
            let error = OrchestratorError.unsupportedMacOS(system.macOSVersion)
            callbacks.onStepUpdate(.systemCheck, .failed(message: error.localizedDescription))
            throw error
        }
        guard system.isRosettaInstalled else {
            let error = OrchestratorError.rosettaMissing
            callbacks.onStepUpdate(.systemCheck, .failed(message: error.localizedDescription))
            throw error
        }
        let archLabel = system.isAppleSilicon ? "Apple Silicon · Rosetta 2" : "Intel"
        callbacks.onStepUpdate(
            .systemCheck,
            .completed(detail: "macOS \(system.macOSVersion) · \(archLabel)")
        )
        callbacks.onLog(.info, "Système validé : macOS \(system.macOSVersion) (\(archLabel))")

        let currentInspection = inspector.inspectWrapper(at: wrapperURL)
        let needsAssembly =
            forceRebuild || !currentInspection.exists || currentInspection.wineVersion == nil

        let templateArchiveURL = cacheDirectory.appendingPathComponent(
            configuration.templateArtifact.name
        )
        let engineArchiveURL = cacheDirectory.appendingPathComponent(
            configuration.engineArtifact.name
        )

        if needsAssembly {
            callbacks.onStepUpdate(
                .downloadTemplate,
                .inProgress(progress: 0, detail: "Connexion à GitHub Releases…")
            )
            callbacks.onLog(.info, "Téléchargement \(configuration.templateArtifact.name)…")
            _ = try await downloader.download(
                artifact: configuration.templateArtifact,
                to: templateArchiveURL
            ) { progress in
                callbacks.onDownloadProgress(.downloadTemplate, progress)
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
                .completed(detail: "v\(configuration.templateArtifact.version) · SHA-256 vérifié")
            )

            callbacks.onStepUpdate(
                .downloadEngine,
                .inProgress(progress: 0, detail: "Connexion à GitHub Releases…")
            )
            callbacks.onLog(.info, "Téléchargement \(configuration.engineArtifact.name)…")
            _ = try await downloader.download(
                artifact: configuration.engineArtifact,
                to: engineArchiveURL
            ) { progress in
                callbacks.onDownloadProgress(.downloadEngine, progress)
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
                .completed(detail: "Wine \(configuration.engineArtifact.version) · SHA-256 vérifié")
            )

            try await assembleWrapperBundle(
                wrapperURL: wrapperURL,
                templateArchiveURL: templateArchiveURL,
                engineArchiveURL: engineArchiveURL,
                callbacks: callbacks
            )
        } else {
            callbacks.onStepUpdate(
                .downloadTemplate,
                .completed(detail: "Déjà présent dans le wrapper")
            )
            callbacks.onStepUpdate(
                .downloadEngine,
                .completed(detail: currentInspection.wineVersion ?? "Wine 11 prêt")
            )
            callbacks.onStepUpdate(
                .assembleWrapper,
                .completed(detail: "Préfixe Windows 10 déjà configuré")
            )
        }

        let afterAssembly = inspector.inspectWrapper(at: wrapperURL)
        if !afterAssembly.hasVCRuntime {
            try await installVCRuntime(in: wrapperURL, callbacks: callbacks)
        } else {
            callbacks.onStepUpdate(
                .installVCRuntime,
                .completed(detail: "vcruntime140.dll déjà installé")
            )
        }

        let updatedInspection = inspector.inspectWrapper(at: wrapperURL)
        if updatedInspection.hasHoYoPlay {
            try configureLauncherPlist(at: wrapperURL)
            callbacks.onStepUpdate(
                .installHoYoPlay,
                .completed(detail: "HoYoPlay détecté et lié")
            )
            return inspector.inspectWrapper(at: wrapperURL)
        }

        let installerURL = cacheDirectory.appendingPathComponent("PetitPlanet_HoYoPlay_latest.exe")
        do {
            callbacks.onStepUpdate(
                .installHoYoPlay,
                .inProgress(progress: 0, detail: "Téléchargement du dernier HoYoPlay officiel…")
            )
            callbacks.onLog(
                .info,
                "Téléchargement du dernier installeur officiel HoYoPlay (Petit Planet)…"
            )
            _ = try await downloader.downloadLatestExecutable(
                from: configuration.hoyoPlayInstallerURL,
                to: installerURL,
                expectedByteCount: 230_000_000
            ) { progress in
                callbacks.onDownloadProgress(.installHoYoPlay, progress)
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
                "Téléchargement auto HoYoPlay indisponible (\(error.localizedDescription)) — bascule en mode manuel."
            )
            callbacks.onStepUpdate(
                .installHoYoPlay,
                .waitingForUser(
                    detail: "Télécharge ou sélectionne l'installeur officiel HoYoPlay (.exe)"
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
        let executable = sikarugirExecutableURL(for: wrapperURL)
        guard FileManager.default.fileExists(atPath: executable.path) else {
            throw OrchestratorError.sikarugirExecutableMissing(executable)
        }

        callbacks.onStepUpdate(
            .installHoYoPlay,
            .inProgress(
                progress: 0.85,
                detail: "Fenêtre HoYoPlay ouverte — installe puis ferme le launcher"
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
            let error = CommandError.nonZeroExit(
                executable: "Sikarugir WSS-installer",
                exitCode: result.exitCode,
                tailOutput: lastLines(result.output)
            )
            callbacks.onStepUpdate(.installHoYoPlay, .failed(message: error.localizedDescription))
            throw error
        }

        let inspection = inspector.inspectWrapper(at: wrapperURL)
        guard inspection.hasHoYoPlay else {
            let error = OrchestratorError.hoyoPlayNotInstalledAfterSetup
            callbacks.onStepUpdate(.installHoYoPlay, .failed(message: error.localizedDescription))
            throw error
        }

        try configureLauncherPlist(at: wrapperURL)
        callbacks.onStepUpdate(
            .installHoYoPlay,
            .completed(detail: "HoYoPlay installé et lié à PetitPlanet.app")
        )
        callbacks.onLog(.info, "Info.plist mis à jour vers \(configuration.launcherExecutablePath)")
        return inspector.inspectWrapper(at: wrapperURL)
    }

    public func launchGame(
        at wrapperURL: URL,
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) async throws {
        let executable = sikarugirExecutableURL(for: wrapperURL)
        guard FileManager.default.fileExists(atPath: executable.path) else {
            throw OrchestratorError.sikarugirExecutableMissing(executable)
        }

        onLog(.command, "Lancement de \(wrapperURL.lastPathComponent) (DXMT + MSync)")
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
        let executable = sikarugirExecutableURL(for: wrapperURL)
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
        onProgress(0.05, "Téléchargement \(artifact.name)…")
        onLog(.info, "Mise à jour du moteur vers \(artifact.name)…")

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

        onProgress(0.82, "Extraction du moteur Wine + DXMT…")
        let callbacks = SetupCallbacks(
            onStepUpdate: { _, _ in },
            onDownloadProgress: { _, _ in },
            onLog: onLog
        )
        try await extractTarXZ(archiveURL: archiveURL, to: stagingDir, callbacks: callbacks)

        let extractedWineURL = stagingDir.appendingPathComponent("wswine.bundle", isDirectory: true)
        guard fileManager.fileExists(atPath: extractedWineURL.path) else {
            throw OrchestratorError.extractedEngineMissing
        }

        onProgress(0.92, "Remplacement du moteur (préfixe et jeu conservés)…")
        let destinationWineURL =
            wrapperURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("SharedSupport", isDirectory: true)
            .appendingPathComponent("wine", isDirectory: true)
        if fileManager.fileExists(atPath: destinationWineURL.path) {
            try fileManager.removeItem(at: destinationWineURL)
        }
        try fileManager.moveItem(at: extractedWineURL, to: destinationWineURL)

        onProgress(1.0, "Moteur mis à jour vers \(artifact.version)")
        onLog(.info, "Moteur Wine mis à jour vers \(artifact.version) sans toucher au préfixe.")
        return inspector.inspectWrapper(at: wrapperURL)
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
            .inProgress(progress: 0.2, detail: "Extraction du template Sikarugir…")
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
            .inProgress(progress: 0.45, detail: "Extraction de Wine 11 + DXMT…")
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
        if fileManager.fileExists(atPath: wrapperURL.path) {
            try fileManager.removeItem(at: wrapperURL)
        }

        callbacks.onStepUpdate(
            .assembleWrapper,
            .inProgress(
                progress: 0.65, detail: "Assemblage du bundle \(wrapperURL.lastPathComponent)…")
        )
        try fileManager.moveItem(at: templateApp, to: wrapperURL)

        let destinationWineURL =
            wrapperURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("SharedSupport", isDirectory: true)
            .appendingPathComponent("wine", isDirectory: true)
        if fileManager.fileExists(atPath: destinationWineURL.path) {
            try fileManager.removeItem(at: destinationWineURL)
        }
        try fileManager.moveItem(at: wineBundleURL, to: destinationWineURL)

        try WrapperPlistManager.applySettings(
            WrapperSettings(
                bundleName: "PetitPlanet",
                bundleIdentifier: configuration.bundleIdentifier,
                programPath: "/nothing.exe",
                enableMetalHUD: configuration.enableMetalHUD,
                enableMSync: configuration.enableMSync,
                enableD3DMetal: false,
                enableDXVK: false
            ),
            to: wrapperURL
        )

        callbacks.onStepUpdate(
            .assembleWrapper,
            .inProgress(progress: 0.85, detail: "Initialisation du préfixe Windows 10…")
        )
        let executable = sikarugirExecutableURL(for: wrapperURL)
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

        callbacks.onStepUpdate(
            .assembleWrapper,
            .completed(detail: "Préfixe Windows 10 · DXMT + MSync prêt")
        )
    }

    private func installVCRuntime(
        in wrapperURL: URL,
        callbacks: SetupCallbacks
    ) async throws {
        try await ensureWinetricksScript(in: wrapperURL, callbacks: callbacks)

        let executable = sikarugirExecutableURL(for: wrapperURL)
        callbacks.onStepUpdate(
            .installVCRuntime,
            .inProgress(progress: 0.35, detail: "Installation silencieuse de vcrun2022…")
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
            let error = CommandError.nonZeroExit(
                executable: "Sikarugir WSS-winetricks",
                exitCode: result.exitCode,
                tailOutput: lastLines(result.output)
            )
            callbacks.onStepUpdate(.installVCRuntime, .failed(message: error.localizedDescription))
            throw error
        }

        callbacks.onStepUpdate(
            .installVCRuntime,
            .completed(detail: "Visual C++ 2022 installé")
        )
    }

    private func ensureWinetricksScript(
        in wrapperURL: URL,
        callbacks: SetupCallbacks
    ) async throws {
        let scriptURL =
            wrapperURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("SharedSupport", isDirectory: true)
            .appendingPathComponent("winetricks")

        if FileManager.default.isExecutableFile(atPath: scriptURL.path) {
            return
        }

        callbacks.onStepUpdate(
            .installVCRuntime,
            .inProgress(progress: 0.15, detail: "Récupération de winetricks (Sikarugir)…")
        )
        callbacks.onLog(.info, "Téléchargement de winetricks depuis Sikarugir-App/winetricks…")

        let (data, response) = try await URLSession.shared.data(
            from: configuration.winetricksScriptURL
        )
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw DownloadError.invalidHTTPResponse(statusCode: http.statusCode)
        }

        try data.write(to: scriptURL, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: scriptURL.path
        )
    }

    private func configureLauncherPlist(at wrapperURL: URL) throws {
        var settings =
            (try? WrapperPlistManager.readSettings(wrapperURL: wrapperURL))
            ?? WrapperSettings()
        settings.programPath = configuration.launcherExecutablePath
        settings.enableD3DMetal = false
        settings.enableDXVK = false
        settings.enableMSync = configuration.enableMSync
        try WrapperPlistManager.applySettings(settings, to: wrapperURL)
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

    private func sikarugirExecutableURL(for wrapperURL: URL) -> URL {
        wrapperURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("MacOS", isDirectory: true)
            .appendingPathComponent("Sikarugir")
    }

    private func lastLines(_ output: String) -> String {
        output
            .split(separator: "\n")
            .suffix(3)
            .joined(separator: " | ")
    }
}

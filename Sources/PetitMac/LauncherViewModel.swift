import AppKit
import Foundation
import Observation
import PetitMacCore

enum LauncherSheet: String, Identifiable {
    case install
    case runtime
    case settings
    case storage
    case diagnostics

    var id: String { rawValue }
}

enum ActiveOperation: Equatable {
    case installingRosetta
    case settingUpRuntime
    case installingGame
    case updatingGame
    case verifyingGame
    case cleaningFiles

    var label: String {
        switch self {
        case .installingRosetta:
            "Installing Rosetta 2"
        case .settingUpRuntime:
            "Setting Up Runtime"
        case .installingGame:
            "Installing"
        case .updatingGame:
            "Updating"
        case .verifyingGame:
            "Verifying"
        case .cleaningFiles:
            "Cleaning"
        }
    }
}

enum LauncherPrimaryAction: Equatable {
    case unsupportedMacOS
    case installRosetta
    case running
    case working
    case resumeDownload
    case installGame
    case setupRuntime
    case updateGame(version: String)
    case play
}

enum LauncherStatusTone: Equatable {
    case active
    case progress
    case ready
    case warning
    case error
    case neutral
}

struct LauncherStatusPresentation: Equatable {
    let label: String
    let tone: LauncherStatusTone
}

@MainActor
@Observable
final class LauncherViewModel {
    var systemStatus: SystemStatus
    var runtimeInspection: RuntimeInspection
    var gameRecord: GameInstallRecord
    var preferences: LauncherPreferences
    var assets: ResolvedHoYoPlayAssets?
    var remoteBuild: SophonBuild?
    var storageSummary = StorageSummary()
    var logs: [LogEntry] = []

    var activeOperation: ActiveOperation?
    var sophonProgress: SophonProgress?
    var runtimeProgress: RuntimeSetupProgress?
    var isGameRunning = false
    var isStoppingGame = false
    var isRefreshingMetadata = false

    var activeSheet: LauncherSheet?
    var isUninstallConfirmationPresented = false
    var isResetAllConfirmationPresented = false
    var errorBanner: String?

    // Draft values inside Install / Voice Packs sheet
    var draftInstallDirectory: URL
    var draftSelectedVoices: Set<VoiceLanguage>

    private let inspector: any SystemInspecting
    private let stateStore: GameStateStore
    private let hoYoPlayService: HoYoPlayService
    private let sophonClient: SophonClient
    private let sophonInstaller: SophonInstaller
    private let runtimeManager: RuntimeManager
    private let gameLauncher: GameLauncher
    private let appVersion: AppVersion

    private var activeTask: Task<Void, Never>?
    private var gameTask: Task<Void, Never>?
    private var didStartBootstrap = false

    init(
        inspector: any SystemInspecting = SystemInspector(),
        stateStore: GameStateStore = GameStateStore(),
        hoYoPlayService: HoYoPlayService = HoYoPlayService(),
        sophonClient: SophonClient = SophonClient(),
        sophonInstaller: SophonInstaller? = nil,
        runtimeManager: RuntimeManager = RuntimeManager(),
        gameLauncher: GameLauncher = GameLauncher(),
        appVersion: AppVersion = .current
    ) {
        self.inspector = inspector
        self.stateStore = stateStore
        self.hoYoPlayService = hoYoPlayService
        self.sophonClient = sophonClient
        self.sophonInstaller = sophonInstaller ?? SophonInstaller(client: sophonClient)
        self.runtimeManager = runtimeManager
        self.gameLauncher = gameLauncher
        self.appVersion = appVersion

        self.systemStatus = inspector.inspectSystem()
        self.runtimeInspection = runtimeManager.inspect()
        let loadedRecord = stateStore.loadRecord()
        let reconciled = loadedRecord.reconciledWithDisk()
        self.gameRecord = reconciled
        if reconciled != loadedRecord {
            try? stateStore.saveRecord(reconciled)
        }
        self.preferences = stateStore.loadPreferences()
        self.draftInstallDirectory = reconciled.installDirectoryURL
        self.draftSelectedVoices = Set(
            reconciled.selectedVoices.isEmpty ? [.english] : reconciled.selectedVoices
        )
    }

    // MARK: - Computed Presentation State

    var isBusy: Bool {
        activeOperation != nil
    }

    var needsRosettaInstall: Bool {
        systemStatus.isAppleSilicon && !systemStatus.isRosettaInstalled
    }

    var isGameInstalled: Bool {
        gameRecord.status == .installed && gameRecord.hasExecutableOnDisk
    }

    var remoteVersionTag: String? {
        remoteBuild?.tag ?? assets?.snapshot.branchInfo?.tag
    }

    var hasGameUpdate: Bool {
        guard isGameInstalled, let remote = remoteVersionTag else { return false }
        guard let installed = gameRecord.installedVersion else { return false }
        return installed != remote
    }

    var needsRuntimeSetup: Bool {
        !runtimeInspection.isReadyForDirectLaunch
            || (preferences.enableCompatibilityLayer && !runtimeInspection.isSteamShimInstalled)
    }

    var needsEngineUpgrade: Bool {
        runtimeInspection.needsEngineUpgrade(pinnedVersion: runtimeManager.engineArtifact.version)
    }

    var needsTemplateUpgrade: Bool {
        runtimeInspection.needsTemplateUpgrade(
            pinnedVersion: runtimeManager.templateArtifact.version
        )
    }

    var needsSteamShimUpgrade: Bool {
        preferences.enableCompatibilityLayer
            && runtimeInspection.needsSteamShimUpgrade(
                pinnedVersion: runtimeManager.steamShimArtifact.version
            )
    }

    var needsRuntimeUpgrade: Bool {
        needsEngineUpgrade || needsTemplateUpgrade || needsSteamShimUpgrade
    }

    var hasRuntimeAttention: Bool {
        needsRuntimeSetup || needsRuntimeUpgrade
    }

    var primaryAction: LauncherPrimaryAction {
        if !systemStatus.isMacOSSupported {
            return .unsupportedMacOS
        }
        if isGameRunning {
            return .running
        }
        if isBusy {
            return .working
        }
        if needsRosettaInstall {
            return .installRosetta
        }
        if gameRecord.status == .paused {
            return .resumeDownload
        }
        if !isGameInstalled {
            return .installGame
        }
        if needsRuntimeSetup {
            return .setupRuntime
        }
        if hasGameUpdate, let remote = remoteVersionTag {
            return .updateGame(version: remote)
        }
        return .play
    }

    var statusPresentation: LauncherStatusPresentation {
        if isGameRunning {
            return LauncherStatusPresentation(label: "Playing", tone: .active)
        }
        if let op = activeOperation {
            let pct = Int((currentProgressFraction * 100).rounded())
            return LauncherStatusPresentation(
                label: pct > 0 ? "\(op.label) \(pct)%" : op.label,
                tone: .progress
            )
        }
        if !systemStatus.isMacOSSupported {
            return LauncherStatusPresentation(label: "Unsupported", tone: .error)
        }
        if needsRosettaInstall {
            return LauncherStatusPresentation(label: "Rosetta Needed", tone: .warning)
        }
        if gameRecord.status == .paused {
            return LauncherStatusPresentation(label: "Paused", tone: .warning)
        }
        if hasGameUpdate, let remote = remoteVersionTag {
            return LauncherStatusPresentation(label: "Update \(remote)", tone: .progress)
        }
        if isGameInstalled && !needsRuntimeSetup {
            return LauncherStatusPresentation(label: "Ready", tone: .ready)
        }
        if isGameInstalled {
            return LauncherStatusPresentation(label: "Runtime Needed", tone: .warning)
        }
        return LauncherStatusPresentation(label: "Not Installed", tone: .neutral)
    }

    var currentProgressFraction: Double {
        if let sophon = sophonProgress {
            return sophon.fractionCompleted
        }
        if let runtime = runtimeProgress {
            return runtime.fractionCompleted
        }
        return 0
    }

    var progressHeadline: String {
        if let sophon = sophonProgress {
            return sophon.formattedHeadline
        }
        if let runtime = runtimeProgress {
            let pct = Int((runtime.fractionCompleted * 100).rounded())
            return "\(runtime.title) \(pct)%"
        }
        return activeOperation?.label ?? "Working…"
    }

    var progressDetail: String {
        if let sophon = sophonProgress {
            return sophon.formattedDetail
        }
        if let runtime = runtimeProgress {
            return runtime.detail
        }
        return ""
    }

    var runtimeSummaryText: String {
        let wine = runtimeInspection.shortWineLabel
        let sync = preferences.enableMSync ? "MSync" : "ESync"
        return "\(wine) · DXMT · \(sync)"
    }

    var runtimeDiagnosticsText: String {
        let wine = runtimeInspection.shortWineLabel
        let dxmt =
            runtimeInspection.dxmtVersion.map { "DXMT \($0)" } ?? "DXMT"
        let sync = preferences.enableMSync ? "MSync" : "ESync"
        return "\(wine) · \(dxmt) · \(sync)"
    }

    var installedVersionBadge: String? {
        guard isGameInstalled else { return nil }
        if let installed = gameRecord.installedVersion {
            if hasGameUpdate, let remote = remoteVersionTag {
                return "\(installed) → \(remote)"
            }
            return installed
        }
        return "Installed"
    }

    var hasLogErrors: Bool {
        logs.contains { $0.level == .error }
    }

    var appVersionLabel: String {
        appVersion.displayLabel
    }

    var appDetailedVersionLabel: String {
        appVersion.detailedLabel
    }

    var menuBarSymbolName: String {
        if isGameRunning {
            return "play.circle.fill"
        }
        if isBusy {
            return "arrow.down.circle.fill"
        }
        return "sparkles"
    }

    var pinnedEngineArtifact: UpstreamArtifact {
        runtimeManager.engineArtifact
    }

    var pinnedTemplateArtifact: UpstreamArtifact {
        runtimeManager.templateArtifact
    }

    var pinnedSteamShimArtifact: UpstreamArtifact {
        runtimeManager.steamShimArtifact
    }

    var abbreviatedInstallPath: String {
        LauncherConfiguration.abbreviatePath(gameRecord.installDirectoryPath)
    }

    var abbreviatedRuntimePath: String {
        LauncherConfiguration.abbreviatePath(runtimeManager.runtimeRoot.path)
    }

    // MARK: - Lifecycle & Refresh

    func bootstrapOnAppear() async {
        guard !didStartBootstrap else { return }
        didStartBootstrap = true

        gameLauncher.recoverInterruptedSession(in: gameRecord.installDirectoryURL)

        if let cached = await hoYoPlayService.loadCached() {
            assets = cached
        }

        async let metadataTask: Void = refreshMetadata(force: false)
        async let storageTask: Void = refreshStorageSummary()
        _ = await (metadataTask, storageTask)
    }

    func refreshState() {
        systemStatus = inspector.inspectSystem()
        runtimeInspection = runtimeManager.inspect()
        if !isBusy {
            let reconciled = gameRecord.reconciledWithDisk()
            if reconciled != gameRecord {
                gameRecord = reconciled
                persistRecord()
            }
        }
        Task {
            await refreshStorageSummary()
        }
    }

    func refreshMetadata(force: Bool = true) async {
        isRefreshingMetadata = true
        defer { isRefreshingMetadata = false }

        if let refreshed = await hoYoPlayService.refresh(force: force) {
            assets = refreshed
            if let branch = refreshed.snapshot.branchInfo {
                do {
                    remoteBuild = try await sophonClient.fetchBuild(branch: branch)
                } catch {
                    appendLog(
                        .warning,
                        "Could not refresh Sophon build metadata: \(error.localizedDescription)"
                    )
                }
            }
        }
    }

    func refreshStorageSummary() async {
        let gameDir = gameRecord.installDirectoryURL
        let runtimeDir = runtimeManager.runtimeRoot
        let prefixDir = runtimeManager.prefixURL
        let cacheDirs = [
            runtimeManager.cacheDirectory,
            hoYoPlayService.cacheDirectory,
        ]
        let summary = await Task.detached(priority: .utility) {
            StorageInspector.inspect(
                gameDirectory: gameDir,
                runtimeDirectory: runtimeDir,
                prefixDirectory: prefixDir,
                cacheDirectories: cacheDirs
            )
        }.value
        storageSummary = summary
    }

    func refreshAll(force: Bool = true) {
        refreshState()
        guard !isRefreshingMetadata else { return }
        Task {
            await refreshMetadata(force: force)
        }
    }

    func prepareForTermination() {
        activeTask?.cancel()
        activeTask = nil
        if isGameRunning {
            gameTask?.cancel()
            gameTask = nil
            gameLauncher.recoverInterruptedSession(in: gameRecord.installDirectoryURL)
        }
    }

    // MARK: - Primary Action Dispatch

    func handlePrimaryAction() {
        switch primaryAction {
        case .unsupportedMacOS:
            errorBanner = "macOS 14.6 or later is required to run Petit Mac."
        case .installRosetta:
            installRosetta()
        case .running:
            stopGame()
        case .working:
            break
        case .installGame:
            openInstallSheet()
        case .resumeDownload:
            startGameDownloadOrUpdate(
                destination: gameRecord.installDirectoryURL,
                voices: gameRecord.selectedVoices.isEmpty ? [.english] : gameRecord.selectedVoices,
                isUpdate: false
            )
        case .setupRuntime:
            activeSheet = .runtime
        case .updateGame:
            startGameDownloadOrUpdate(
                destination: gameRecord.installDirectoryURL,
                voices: gameRecord.selectedVoices.isEmpty ? [.english] : gameRecord.selectedVoices,
                isUpdate: true
            )
        case .play:
            launchGame()
        }
    }

    func openInstallSheet() {
        draftInstallDirectory = gameRecord.installDirectoryURL
        draftSelectedVoices = Set(
            gameRecord.selectedVoices.isEmpty ? [.english] : gameRecord.selectedVoices
        )
        activeSheet = .install
        if remoteBuild == nil {
            Task { await refreshMetadata(force: true) }
        }
    }

    // MARK: - Rosetta & Runtime Management

    func installRosetta() {
        guard !isBusy && !isGameRunning else { return }
        errorBanner = nil
        activeOperation = .installingRosetta
        runtimeProgress = RuntimeSetupProgress(
            fractionCompleted: 0.35,
            title: "Installing Rosetta 2",
            detail: "Required once on Apple Silicon…"
        )

        let manager = runtimeManager
        let onLog = makeLogHandler()

        activeTask = Task {
            do {
                try await manager.installRosetta(onLog: onLog)
                activeOperation = nil
                runtimeProgress = nil
                refreshState()
                appendLog(.info, "Rosetta 2 installed successfully.")
            } catch is CancellationError {
                activeOperation = nil
                runtimeProgress = nil
                appendLog(.warning, "Rosetta 2 installation cancelled.")
            } catch {
                activeOperation = nil
                runtimeProgress = nil
                reportError(error.localizedDescription)
            }
        }
    }

    func setupOrUpdateRuntime() {
        guard !isBusy && !isGameRunning else { return }
        errorBanner = nil
        activeOperation = .settingUpRuntime
        runtimeProgress = RuntimeSetupProgress(
            fractionCompleted: 0.02,
            title: "Preparing Runtime",
            detail: "Checking Wine 11 + DXMT…"
        )

        let manager = runtimeManager
        let includeShim = preferences.enableCompatibilityLayer
        let retina = preferences.enableRetinaMode
        let onLog = makeLogHandler()
        let onRuntimeProgress = makeRuntimeProgressHandler()

        activeTask = Task {
            do {
                let updated = try await manager.installOrRepairRuntime(
                    includeSteamShim: includeShim,
                    enableRetinaMode: retina,
                    onProgress: onRuntimeProgress,
                    onLog: onLog
                )
                runtimeInspection = updated
                activeOperation = nil
                runtimeProgress = nil
                await refreshStorageSummary()
            } catch is CancellationError {
                activeOperation = nil
                runtimeProgress = nil
                appendLog(.warning, "Runtime setup cancelled.")
                refreshState()
            } catch let error as DownloadError where error.isCancelled {
                activeOperation = nil
                runtimeProgress = nil
                appendLog(.warning, "Runtime download cancelled.")
                refreshState()
            } catch {
                activeOperation = nil
                runtimeProgress = nil
                reportError(error.localizedDescription)
            }
        }
    }

    // MARK: - Sophon Game Install, Update, Verify & Adopt

    func startInstallFromSheet() {
        let voices = VoiceLanguage.allCases.filter { draftSelectedVoices.contains($0) }
        let effectiveVoices = voices.isEmpty ? [.english] : voices
        let destination = draftInstallDirectory
        activeSheet = nil
        startGameDownloadOrUpdate(
            destination: destination,
            voices: effectiveVoices,
            isUpdate: isGameInstalled
        )
    }

    func startGameDownloadOrUpdate(
        destination: URL,
        voices: [VoiceLanguage],
        isUpdate: Bool
    ) {
        guard !isBusy && !isGameRunning else { return }
        errorBanner = nil
        activeOperation = isUpdate ? .updatingGame : .installingGame
        sophonProgress = SophonProgress(
            phase: .fetchingMetadata,
            completedBytes: 0,
            totalBytes: 0
        )

        let installer = sophonInstaller
        let manager = runtimeManager
        let shouldSetupRuntime = needsRuntimeSetup
        let includeShim = preferences.enableCompatibilityLayer
        let retina = preferences.enableRetinaMode
        let onLog = makeLogHandler()
        let onSophonProgress = makeSophonProgressHandler()
        let onRuntimeProgress = makeRuntimeProgressHandler()

        activeTask = Task {
            do {
                let build = try await resolveRemoteBuild()

                gameRecord.installDirectoryPath = destination.path
                gameRecord.selectedVoices = voices
                gameRecord.status = .installing
                persistRecord()

                _ = try await installer.installOrRepair(
                    build: build,
                    voices: voices,
                    to: destination,
                    onProgress: onSophonProgress,
                    onLog: onLog
                )

                gameRecord.installedVersion = build.tag
                gameRecord.installedBuildID = build.buildID
                gameRecord.status = .installed
                persistRecord()

                if shouldSetupRuntime {
                    sophonProgress = nil
                    activeOperation = .settingUpRuntime
                    let updatedRuntime = try await manager.installOrRepairRuntime(
                        includeSteamShim: includeShim,
                        enableRetinaMode: retina,
                        onProgress: onRuntimeProgress,
                        onLog: onLog
                    )
                    runtimeInspection = updatedRuntime
                }

                activeOperation = nil
                sophonProgress = nil
                runtimeProgress = nil
                await refreshStorageSummary()
            } catch is CancellationError {
                handleCancelledDownload()
            } catch let error as DownloadError where error.isCancelled {
                handleCancelledDownload()
            } catch {
                if gameRecord.status == .installing {
                    gameRecord.status = .paused
                    persistRecord()
                }
                activeOperation = nil
                sophonProgress = nil
                runtimeProgress = nil
                reportError(error.localizedDescription)
            }
        }
    }

    func verifyAndRepairGame() {
        guard isGameInstalled, !isBusy, !isGameRunning else { return }
        errorBanner = nil
        activeSheet = nil
        activeOperation = .verifyingGame
        sophonProgress = SophonProgress(
            phase: .fetchingMetadata,
            completedBytes: 0,
            totalBytes: 0
        )

        let destination = gameRecord.installDirectoryURL
        let voices = gameRecord.selectedVoices.isEmpty ? [.english] : gameRecord.selectedVoices
        let installer = sophonInstaller
        let onLog = makeLogHandler()
        let onSophonProgress = makeSophonProgressHandler()

        activeTask = Task {
            do {
                let build = try await resolveRemoteBuild()

                let summary = try await installer.installOrRepair(
                    build: build,
                    voices: voices,
                    to: destination,
                    onProgress: onSophonProgress,
                    onLog: onLog
                )

                gameRecord.installedVersion = build.tag
                gameRecord.installedBuildID = build.buildID
                gameRecord.status = .installed
                persistRecord()
                activeOperation = nil
                sophonProgress = nil
                appendLog(
                    .info,
                    "Verification complete: \(summary.verifiedFiles) intact, \(summary.repairedFiles) repaired."
                )
                await refreshStorageSummary()
            } catch is CancellationError {
                activeOperation = nil
                sophonProgress = nil
                appendLog(.warning, "Verification paused.")
            } catch {
                activeOperation = nil
                sophonProgress = nil
                reportError(error.localizedDescription)
            }
        }
    }

    func adoptExistingInstallation(at folderURL: URL) {
        let exe = folderURL.appendingPathComponent("PetitPlanet.exe")
        guard FileManager.default.fileExists(atPath: exe.path) else {
            reportError("PetitPlanet.exe was not found in \"\(folderURL.lastPathComponent)\".")
            return
        }
        gameLauncher.recoverInterruptedSession(in: folderURL)
        gameRecord.installDirectoryPath = folderURL.path
        gameRecord.installedVersion = nil
        gameRecord.installedBuildID = nil
        gameRecord.status = .installed
        draftInstallDirectory = folderURL
        persistRecord()
        activeSheet = nil
        appendLog(.info, "Adopted existing Petit Planet installation at \(folderURL.path).")
        Task { await refreshStorageSummary() }
    }

    func pauseOrCancelActiveOperation() {
        guard activeOperation != .cleaningFiles else { return }
        activeTask?.cancel()
        activeTask = nil
    }

    // MARK: - Launching & Stopping Petit Planet

    func launchGame() {
        guard isGameInstalled, !needsRuntimeSetup, !isBusy, !isGameRunning else { return }
        errorBanner = nil
        isGameRunning = true
        isStoppingGame = false

        let installDir = gameRecord.installDirectoryURL
        let runtime = runtimeInspection
        let prefs = preferences
        let launcher = gameLauncher
        let onLog = makeLogHandler()
        let sessionStartedAt = Date()

        gameTask = Task {
            do {
                let elapsed = try await launcher.launch(
                    installDirectory: installDir,
                    runtime: runtime,
                    preferences: prefs,
                    onLog: onLog
                )
                if !isStoppingGame {
                    isGameRunning = false
                }
                gameTask = nil
                recordPlaySession(seconds: elapsed)
                appendLog(.info, "Petit Planet exited cleanly.")
            } catch is CancellationError {
                let elapsed = max(Date().timeIntervalSince(sessionStartedAt), 0)
                if !isStoppingGame {
                    isGameRunning = false
                }
                gameTask = nil
                recordPlaySession(seconds: elapsed)
                appendLog(.info, "Petit Planet session stopped.")
            } catch {
                if !isStoppingGame {
                    isGameRunning = false
                }
                gameTask = nil
                reportError(error.localizedDescription)
            }
        }
    }

    func stopGame() {
        guard isGameRunning, !isStoppingGame else { return }
        isStoppingGame = true
        let runtime = runtimeInspection
        let installDir = gameRecord.installDirectoryURL
        let launcher = gameLauncher
        let onLog = makeLogHandler()
        let runningTask = gameTask
        gameTask = nil
        runningTask?.cancel()

        Task {
            await runningTask?.value
            await launcher.stop(runtime: runtime, installDirectory: installDir, onLog: onLog)
            isStoppingGame = false
            isGameRunning = false
        }
    }

    // MARK: - Preferences

    func updateMetalHUD(_ enabled: Bool) {
        guard !isGameRunning else { return }
        preferences.enableMetalHUD = enabled
        persistPreferences()
        appendLog(
            .info, enabled ? "Metal Performance HUD enabled." : "Metal Performance HUD disabled.")
    }

    func updateMSync(_ enabled: Bool) {
        guard !isGameRunning else { return }
        preferences.enableMSync = enabled
        persistPreferences()
        appendLog(
            .info, enabled ? "MSync synchronization enabled." : "ESync synchronization enabled.")
    }

    func updateRetinaMode(_ enabled: Bool) {
        guard !isGameRunning else { return }
        preferences.enableRetinaMode = enabled
        persistPreferences()
        if runtimeInspection.isPrefixInitialized {
            do {
                try WineRegistryManager.applyPrefixSettings(
                    enableRetinaMode: enabled,
                    windowsVersion: "win11",
                    toPrefix: runtimeInspection.prefixURL
                )
            } catch {
                appendLog(
                    .warning,
                    "Could not update Retina setting in Wine prefix: \(error.localizedDescription)"
                )
            }
        }
        appendLog(
            .info, enabled ? "Retina resolution (HiDPI) enabled." : "Retina resolution disabled.")
    }

    func updateFrameRateLimit(_ limit: FrameRateLimit) {
        guard !isGameRunning else { return }
        preferences.frameRateLimit = limit
        persistPreferences()
        appendLog(
            .info,
            limit == .unlimited
                ? "Frame rate limit disabled." : "Frame rate limit set to \(limit.rawValue) FPS."
        )
    }

    func updateCompatibilityLayer(_ enabled: Bool) {
        guard !isGameRunning else { return }
        preferences.enableCompatibilityLayer = enabled
        persistPreferences()
        appendLog(
            .info,
            enabled
                ? "Wine direct-launch compatibility enabled."
                : "Wine direct-launch compatibility disabled."
        )
    }

    // MARK: - Storage & Cleanup

    func clearCaches() {
        guard !isBusy else { return }
        errorBanner = nil
        activeOperation = .cleaningFiles
        let targets = [
            runtimeManager.cacheDirectory,
            hoYoPlayService.cacheDirectory,
        ]
        activeTask = Task {
            await Task.detached(priority: .userInitiated) {
                let fileManager = FileManager.default
                for target in targets where fileManager.fileExists(atPath: target.path) {
                    try? fileManager.removeItem(at: target)
                }
            }.value
            assets = nil
            activeOperation = nil
            appendLog(.info, "Cleared download and artwork caches.")
            await refreshStorageSummary()
            await refreshMetadata(force: true)
        }
    }

    func resetWinePrefix() {
        guard !isBusy && !isGameRunning else { return }
        errorBanner = nil
        activeOperation = .cleaningFiles
        let manager = runtimeManager
        activeTask = Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try manager.resetPrefix()
                }.value
                runtimeInspection = manager.inspect()
                activeOperation = nil
                appendLog(.info, "Wine prefix reset. Re-run runtime setup before launching.")
                await refreshStorageSummary()
            } catch {
                activeOperation = nil
                reportError(error.localizedDescription)
            }
        }
    }

    func uninstallGame() {
        guard !isBusy && !isGameRunning else { return }
        errorBanner = nil
        activeOperation = .cleaningFiles
        let dir = gameRecord.installDirectoryURL
        activeTask = Task {
            do {
                try await Self.removeDirectoryOffMainActor(dir)
                markGameUninstalled()
                activeOperation = nil
                appendLog(.info, "Uninstalled Petit Planet game files.")
                await refreshStorageSummary()
            } catch {
                activeOperation = nil
                reportError("Could not remove game folder: \(error.localizedDescription)")
            }
        }
    }

    func resetEverything() {
        guard !isBusy && !isGameRunning else { return }
        errorBanner = nil
        activeOperation = .cleaningFiles
        let gameDir = gameRecord.installDirectoryURL
        let manager = runtimeManager
        let hoYoCacheURL = hoYoPlayService.cacheDirectory
        activeTask = Task {
            do {
                try await Self.removeDirectoryOffMainActor(gameDir)
                markGameUninstalled()

                try await Task.detached(priority: .userInitiated) {
                    try manager.resetRuntime()
                    if FileManager.default.fileExists(atPath: hoYoCacheURL.path) {
                        try? FileManager.default.removeItem(at: hoYoCacheURL)
                    }
                }.value

                runtimeInspection = manager.inspect()
                assets = nil
                remoteBuild = nil
                gameRecord.totalPlaySeconds = 0
                gameRecord.lastPlayedAt = nil
                persistRecord()
                errorBanner = nil
                activeOperation = nil
                appendLog(.info, "Reset Petit Mac installation, runtime, prefix, and caches.")
                await refreshStorageSummary()
                await refreshMetadata(force: true)
            } catch {
                activeOperation = nil
                reportError(error.localizedDescription)
            }
        }
    }

    private func markGameUninstalled() {
        gameRecord.status = .notInstalled
        gameRecord.installedVersion = nil
        gameRecord.installedBuildID = nil
        persistRecord()
    }

    private static func removeDirectoryOffMainActor(_ url: URL) async throws {
        try await Task.detached(priority: .userInitiated) {
            let fileManager = FileManager.default
            if fileManager.fileExists(atPath: url.path) {
                try fileManager.removeItem(at: url)
            }
        }.value
    }

    // MARK: - Finder & Browser Helpers

    func chooseInstallDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose Folder"
        panel.message = "Choose where Petit Planet will be installed."
        panel.directoryURL = draftInstallDirectory.deletingLastPathComponent()
        if panel.runModal() == .OK, let selected = panel.url {
            let folder =
                selected.lastPathComponent == "Petit Planet"
                ? selected
                : selected.appendingPathComponent("Petit Planet", isDirectory: true)
            draftInstallDirectory = folder
        }
    }

    func chooseExistingInstallationFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.prompt = "Use Installation"
        panel.message = "Select the folder containing PetitPlanet.exe."
        if panel.runModal() == .OK, let selected = panel.url {
            adoptExistingInstallation(at: selected)
        }
    }

    func revealGameFolderInFinder() {
        let dir = gameRecord.installDirectoryURL
        if FileManager.default.fileExists(atPath: dir.path) {
            NSWorkspace.shared.activateFileViewerSelecting([dir])
        } else {
            let parent = dir.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            NSWorkspace.shared.open(parent)
        }
    }

    func revealRuntimeFolderInFinder() {
        let dir = LauncherConfiguration.applicationSupportURL()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    func openExternalURL(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    // MARK: - Logs & Errors

    func reportError(_ message: String) {
        errorBanner = message
        appendLog(.error, message)
    }

    func clearLogs() {
        logs.removeAll()
    }

    func copyLogsToPasteboard() {
        let content = logs.map {
            "\($0.formattedTimestamp) [\($0.level.rawValue.uppercased())] \($0.message)"
        }
        .joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(content, forType: .string)
    }

    // MARK: - Private Helpers

    private func resolveRemoteBuild() async throws -> SophonBuild {
        if let existing = remoteBuild {
            return existing
        }
        guard let branch = await hoYoPlayService.fetchLatestBranchInfo() else {
            throw SophonError.invalidBuildResponse("Could not reach HoYoPlay branch API.")
        }
        let fetched = try await sophonClient.fetchBuild(branch: branch)
        remoteBuild = fetched
        return fetched
    }

    private func handleCancelledDownload() {
        if gameRecord.status == .installing {
            gameRecord.status = .paused
            persistRecord()
            appendLog(.warning, "Download paused — click Resume anytime to continue.")
        } else {
            appendLog(.warning, "Operation cancelled.")
        }
        activeOperation = nil
        sophonProgress = nil
        runtimeProgress = nil
        refreshState()
    }

    private func recordPlaySession(seconds: TimeInterval) {
        guard seconds >= 5 else { return }
        gameRecord.totalPlaySeconds += seconds
        gameRecord.lastPlayedAt = Date()
        persistRecord()
    }

    private func persistRecord() {
        try? stateStore.saveRecord(gameRecord)
    }

    private func persistPreferences() {
        try? stateStore.savePreferences(preferences)
    }

    private func makeLogHandler() -> @Sendable (LogEntry.Level, String) -> Void {
        { [weak self] level, message in
            Task { @MainActor in
                self?.appendLog(level, message)
            }
        }
    }

    private func makeSophonProgressHandler() -> @Sendable (SophonProgress) -> Void {
        { [weak self] progress in
            Task { @MainActor in
                self?.sophonProgress = progress
            }
        }
    }

    private func makeRuntimeProgressHandler() -> @Sendable (RuntimeSetupProgress) -> Void {
        { [weak self] progress in
            Task { @MainActor in
                self?.runtimeProgress = progress
            }
        }
    }

    private func appendLog(_ level: LogEntry.Level, _ message: String) {
        logs.append(LogEntry(level: level, message: message))
        if logs.count > 500 {
            logs.removeFirst(logs.count - 500)
        }
    }
}

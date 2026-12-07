import AppKit
import Foundation
import Observation
import PetitMacCore

enum LauncherMode: Equatable {
    case welcome
    case setup
    case ready
    case running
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

extension SetupStepID {
    var friendlyTitle: String {
        switch self {
        case .systemCheck:
            "Mac Compatibility"
        case .downloadTemplate:
            "App Container"
        case .downloadEngine:
            "Graphics & Wine Engine"
        case .assembleWrapper:
            "Game Environment"
        case .installVCRuntime:
            "Windows Libraries"
        case .installHoYoPlay:
            "HoYoPlay Launcher"
        }
    }

    var friendlySubtitle: String {
        switch self {
        case .systemCheck:
            "Checks macOS 14.6+ and Rosetta 2"
        case .downloadTemplate:
            "Open-source Sikarugir container (SHA-256 verified)"
        case .downloadEngine:
            "Wine 11 + native Metal DXMT (SHA-256 verified)"
        case .assembleWrapper:
            "Creates an isolated Windows environment on your Mac"
        case .installVCRuntime:
            "Visual C++ libraries required by HoYoPlay"
        case .installHoYoPlay:
            "Official HoYoPlay client for Petit Planet"
        }
    }
}

@MainActor
@Observable
final class LauncherViewModel {
    var systemStatus: SystemStatus
    var wrapperInspection: WrapperInspection
    var steps: [SetupStepState]
    var logs: [LogEntry] = []
    var detectedInstallerURL: URL?

    var isWorking = false
    var isGameRunning = false
    var isUpdatingEngine = false
    var updateProgress: Double = 0
    var updateStatusText: String?

    var isLogsSheetPresented = false
    var isSettingsPopoverPresented = false
    var isFileImporterPresented = false
    var isResetConfirmationPresented = false
    var showWelcomeStepsDisclosure = false
    var errorBanner: String?

    var enableMetalHUD = false
    var enableMSync = true

    private let inspector: any WrapperInspecting
    private let orchestrator: SetupOrchestrator
    private let appVersion: AppVersion
    private var activeTask: Task<Void, Never>?
    private var gameTask: Task<Void, Never>?

    init(
        inspector: any WrapperInspecting = WrapperInspector(),
        orchestrator: SetupOrchestrator = SetupOrchestrator(),
        appVersion: AppVersion = .current
    ) {
        self.inspector = inspector
        self.orchestrator = orchestrator
        self.appVersion = appVersion
        self.systemStatus = inspector.inspectSystem()
        self.wrapperInspection = inspector.inspectManagedWrapper()
        self.steps = SetupStepID.allCases.map { SetupStepState(id: $0) }
        self.detectedInstallerURL = inspector.detectInstallerInDownloads()
        syncSettingsFromInspection()
        syncStepsFromInspection()
    }

    var launcherMode: LauncherMode {
        if isGameRunning {
            return .running
        }
        if isReadyToPlay {
            return .ready
        }
        if isWorking || hasStartedSetup {
            return .setup
        }
        return .welcome
    }

    var statusPresentation: LauncherStatusPresentation {
        if isGameRunning {
            return LauncherStatusPresentation(label: "Playing", tone: .active)
        }
        if isUpdatingEngine {
            return LauncherStatusPresentation(label: "Updating", tone: .progress)
        }
        if isWorking {
            return LauncherStatusPresentation(label: "Setting Up", tone: .progress)
        }
        if isReadyToPlay {
            return LauncherStatusPresentation(label: "Ready", tone: .ready)
        }
        if !systemStatus.isMacOSSupported {
            return LauncherStatusPresentation(label: "Unsupported", tone: .error)
        }
        if needsRosettaInstall {
            return LauncherStatusPresentation(label: "Needs Rosetta", tone: .warning)
        }
        return LauncherStatusPresentation(label: "Setup", tone: .neutral)
    }

    var hasStartedSetup: Bool {
        if wrapperInspection.exists {
            return true
        }
        return steps.contains { step in
            guard step.id != .systemCheck else { return false }
            switch step.status {
            case .pending:
                return false
            case .inProgress, .waitingForUser, .completed, .failed:
                return true
            }
        }
    }

    var shouldShowHoYoPlayCard: Bool {
        guard !isReadyToPlay,
            let step = steps.first(where: { $0.id == .installHoYoPlay })
        else { return false }

        switch step.status {
        case .waitingForUser, .failed:
            return true
        default:
            return false
        }
    }

    var isWaitingForHoYoPlayWindow: Bool {
        guard isWorking,
            let step = steps.first(where: { $0.id == .installHoYoPlay }),
            case .inProgress(let progress, _) = step.status
        else { return false }
        return (progress ?? 0) >= 0.8
    }

    var needsRosettaInstall: Bool {
        systemStatus.isAppleSilicon && !systemStatus.isRosettaInstalled
    }

    var hasLogErrors: Bool {
        logs.contains { $0.level == .error }
    }

    var overallProgress: Double {
        if isUpdatingEngine {
            return updateProgress
        }
        return SetupStepState.computeOverallProgress(for: steps)
    }

    var overallPercentText: String {
        "\(Int((overallProgress * 100).rounded()))%"
    }

    var completedStepCount: Int {
        steps.filter { $0.status.isCompleted }.count
    }

    var isReadyToPlay: Bool {
        wrapperInspection.isReadyToLaunch
    }

    var pinnedEngineArtifact: UpstreamArtifact {
        orchestrator.configuration.engineArtifact
    }

    var needsEngineUpgrade: Bool {
        wrapperInspection.needsPinnedEngineUpgrade(
            pinnedVersion: pinnedEngineArtifact.version
        )
    }

    var isBusy: Bool {
        isWorking || isUpdatingEngine
    }

    var runtimeSummaryText: String {
        let wine = shortWineVersionLabel
        let sync = enableMSync ? "MSync" : "ESync"
        return "\(wine) · DXMT · \(sync)"
    }

    var appVersionLabel: String {
        appVersion.displayLabel
    }

    var appVersionDetail: String {
        appVersion.detailedLabel
    }

    var shortWineVersionLabel: String {
        WineVersionParser.shortLabel(for: wrapperInspection.wineVersion)
    }

    var abbreviatedWrapperPath: String {
        let path = wrapperInspection.wrapperURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    var activeStep: SetupStepState? {
        steps.first(where: { $0.status.isInProgress })
            ?? steps.first(where: {
                if case .waitingForUser = $0.status { return true }
                return false
            })
            ?? steps.first(where: { $0.status.isFailed })
    }

    var headlineStatus: String {
        if isGameRunning {
            return "Playing Petit Planet"
        }
        if isUpdatingEngine {
            return "Updating Engine"
        }
        if let active = activeStep {
            return active.id.friendlyTitle
        }
        if isReadyToPlay {
            return "Ready to Play"
        }
        if !systemStatus.isMacOSSupported {
            return "macOS Update Required"
        }
        if needsRosettaInstall {
            return "Rosetta 2 Required"
        }
        return "Ready to Set Up"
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

    func refreshState() {
        systemStatus = inspector.inspectSystem()
        wrapperInspection = inspector.inspectManagedWrapper()
        detectedInstallerURL = inspector.detectInstallerInDownloads()
        syncSettingsFromInspection()
        if !isBusy {
            syncStepsFromInspection()
        }
    }

    func recheckDownloadsFolder() {
        detectedInstallerURL = inspector.detectInstallerInDownloads()
    }

    func reportError(_ message: String) {
        errorBanner = message
        appendLog(.error, message)
    }

    func prepareForTermination() {
        activeTask?.cancel()
        activeTask = nil
    }

    func resetManagedInstallation() {
        guard !isBusy && !isGameRunning else { return }
        do {
            try orchestrator.resetManagedInstallation(at: wrapperInspection.wrapperURL)
            wrapperInspection = inspector.inspectManagedWrapper()
            detectedInstallerURL = inspector.detectInstallerInDownloads()
            errorBanner = nil
            showWelcomeStepsDisclosure = false
            syncSettingsFromInspection()
            syncStepsFromInspection()
            appendLog(.info, "Petit Mac installation and cache reset.")
        } catch {
            reportError(error.localizedDescription)
        }
    }

    func installPinnedEngineUpgrade() {
        guard needsEngineUpgrade, !isBusy, !isGameRunning else { return }
        let artifact = pinnedEngineArtifact
        errorBanner = nil
        isUpdatingEngine = true
        updateProgress = 0
        updateStatusText = "Updating engine to \(artifact.version)…"

        let targetURL = wrapperInspection.wrapperURL
        let orchestrator = self.orchestrator
        let onLog = makeLogHandler()
        let onProgress: @Sendable (Double, String) -> Void = { [weak self] progress, detail in
            Task { @MainActor in
                self?.updateProgress = progress
                self?.updateStatusText = detail
            }
        }

        activeTask = Task {
            do {
                let updated = try await orchestrator.updateEngine(
                    to: artifact,
                    in: targetURL,
                    onProgress: onProgress,
                    onLog: onLog
                )
                wrapperInspection = updated
                isUpdatingEngine = false
                updateStatusText = nil
                syncStepsFromInspection()
            } catch is CancellationError {
                isUpdatingEngine = false
                updateStatusText = nil
                appendLog(.warning, "Engine update cancelled.")
            } catch let error as DownloadError where error.isCancelled {
                isUpdatingEngine = false
                updateStatusText = nil
                appendLog(.warning, "Engine update cancelled.")
            } catch {
                isUpdatingEngine = false
                updateStatusText = nil
                reportError(error.localizedDescription)
            }
        }
    }

    func startAutomatedSetup() {
        guard !isBusy && !isGameRunning else { return }
        errorBanner = nil
        isWorking = true

        let targetURL = LauncherConfiguration.managedWrapperURL()
        let callbacks = makeCallbacks()
        let orchestrator = self.orchestrator

        activeTask = Task {
            do {
                let result = try await orchestrator.prepareWrapper(
                    at: targetURL,
                    forceRebuild: false,
                    callbacks: callbacks
                )
                wrapperInspection = result
                detectedInstallerURL = inspector.detectInstallerInDownloads()
                syncSettingsFromInspection()
                isWorking = false

                if !result.hasHoYoPlay, let installer = detectedInstallerURL {
                    appendLog(
                        .info,
                        "Installer detected in Downloads: \(installer.lastPathComponent)"
                    )
                }
            } catch is CancellationError {
                appendLog(.warning, "Installation cancelled.")
                isWorking = false
                refreshState()
            } catch let error as DownloadError where error.isCancelled {
                appendLog(.warning, "Download cancelled.")
                isWorking = false
                refreshState()
            } catch {
                reportError(error.localizedDescription)
                isWorking = false
            }
        }
    }

    func installRosetta() {
        guard !isBusy && !isGameRunning else { return }
        errorBanner = nil
        isWorking = true
        updateStep(
            .systemCheck,
            status: .inProgress(progress: 0.4, detail: "Installing Rosetta 2…")
        )

        let orchestrator = self.orchestrator
        let onLog = makeLogHandler()
        activeTask = Task {
            do {
                try await orchestrator.installRosetta(onLog: onLog)
                isWorking = false
                refreshState()
            } catch is CancellationError {
                appendLog(.warning, "Rosetta 2 installation cancelled.")
                isWorking = false
                refreshState()
            } catch {
                updateStep(.systemCheck, status: .failed(message: error.localizedDescription))
                reportError(error.localizedDescription)
                isWorking = false
            }
        }
    }

    func runHoYoPlayInstaller(installerURL: URL) {
        guard !isBusy && !isGameRunning else { return }
        guard installerURL.pathExtension.lowercased() == "exe",
            ExecutableValidator.isValidWindowsExecutable(at: installerURL)
        else {
            reportError("Please provide a valid Windows HoYoPlay installer (.exe).")
            return
        }

        errorBanner = nil
        isWorking = true

        let targetURL = wrapperInspection.wrapperURL
        let callbacks = makeCallbacks()
        let orchestrator = self.orchestrator

        activeTask = Task {
            do {
                let result = try await orchestrator.runHoYoPlayInstaller(
                    installerURL: installerURL,
                    in: targetURL,
                    callbacks: callbacks
                )
                wrapperInspection = result
                syncSettingsFromInspection()
                isWorking = false
            } catch is CancellationError {
                appendLog(.warning, "HoYoPlay installation cancelled.")
                isWorking = false
                refreshState()
            } catch {
                reportError(error.localizedDescription)
                isWorking = false
            }
        }
    }

    func launchGame() {
        guard isReadyToPlay, !isGameRunning, !isBusy else { return }
        errorBanner = nil
        isGameRunning = true

        let targetURL = wrapperInspection.wrapperURL
        let orchestrator = self.orchestrator
        let onLog = makeLogHandler()

        gameTask = Task {
            do {
                try await orchestrator.launchGame(at: targetURL, onLog: onLog)
                isGameRunning = false
                gameTask = nil
                appendLog(.info, "Session exited cleanly.")
            } catch is CancellationError {
                isGameRunning = false
                gameTask = nil
                appendLog(.info, "Game session stopped.")
            } catch {
                isGameRunning = false
                gameTask = nil
                reportError(error.localizedDescription)
            }
        }
    }

    func stopGame() {
        guard isGameRunning else { return }
        let targetURL = wrapperInspection.wrapperURL
        let orchestrator = self.orchestrator
        let onLog = makeLogHandler()
        gameTask?.cancel()
        gameTask = nil
        Task {
            await orchestrator.stopGame(at: targetURL, onLog: onLog)
            isGameRunning = false
        }
    }

    func cancelCurrentTask() {
        activeTask?.cancel()
        activeTask = nil
    }

    func updateMetalHUD(_ enabled: Bool) {
        guard !isBusy && !isGameRunning else { return }
        enableMetalHUD = enabled
        persistCurrentSettings(
            logMessage: enabled
                ? "Metal Performance HUD enabled."
                : "Metal Performance HUD disabled."
        )
    }

    func updateMSync(_ enabled: Bool) {
        guard !isBusy && !isGameRunning else { return }
        enableMSync = enabled
        persistCurrentSettings(
            logMessage: enabled ? "MSync enabled." : "MSync disabled."
        )
    }

    func openHoYoPlayPortal() {
        NSWorkspace.shared.open(orchestrator.configuration.hoyoPlayPortalURL)
    }

    func revealWrapperInFinder() {
        if wrapperInspection.exists {
            NSWorkspace.shared.activateFileViewerSelecting([wrapperInspection.wrapperURL])
        } else {
            let parent = wrapperInspection.wrapperURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            NSWorkspace.shared.open(parent)
        }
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

    private func persistCurrentSettings(logMessage: String) {
        guard wrapperInspection.exists else { return }
        do {
            wrapperInspection = try orchestrator.updateWrapperSettings(
                at: wrapperInspection.wrapperURL,
                enableMetalHUD: enableMetalHUD,
                enableMSync: enableMSync
            )
            appendLog(.info, logMessage)
        } catch {
            syncSettingsFromInspection()
            reportError(error.localizedDescription)
        }
    }

    private func makeLogHandler() -> @Sendable (LogEntry.Level, String) -> Void {
        { [weak self] level, message in
            Task { @MainActor in
                self?.appendLog(level, message)
            }
        }
    }

    private func makeCallbacks() -> SetupCallbacks {
        SetupCallbacks(
            onStepUpdate: { [weak self] stepID, status in
                Task { @MainActor in
                    self?.updateStep(stepID, status: status)
                }
            },
            onLog: makeLogHandler()
        )
    }

    private func updateStep(_ id: SetupStepID, status: StepStatus) {
        guard let index = steps.firstIndex(where: { $0.id == id }) else { return }
        steps[index].status = status
    }

    private func appendLog(_ level: LogEntry.Level, _ message: String) {
        logs.append(LogEntry(level: level, message: message))
        if logs.count > 400 {
            logs.removeFirst(logs.count - 400)
        }
    }

    private func syncSettingsFromInspection() {
        if let settings = wrapperInspection.settings {
            enableMetalHUD = settings.enableMetalHUD
            enableMSync = settings.enableMSync
        } else {
            enableMetalHUD = false
            enableMSync = true
        }
    }

    private func syncStepsFromInspection() {
        let archLabel = systemStatus.isAppleSilicon ? "Apple Silicon" : "Intel"
        if systemStatus.isReady {
            let rosettaLabel = systemStatus.isAppleSilicon ? " · Rosetta 2" : ""
            updateStep(
                .systemCheck,
                status: .completed(
                    detail: "macOS \(systemStatus.macOSVersion) · \(archLabel)\(rosettaLabel)"
                )
            )
        } else if !systemStatus.isMacOSSupported {
            updateStep(
                .systemCheck,
                status: .failed(
                    message: "macOS 14.6+ required (detected: \(systemStatus.macOSVersion))"
                )
            )
        } else {
            updateStep(
                .systemCheck,
                status: .waitingForUser(detail: "Rosetta 2 required on Apple Silicon")
            )
        }

        if wrapperInspection.exists && wrapperInspection.wineVersion != nil {
            updateStep(.downloadTemplate, status: .completed(detail: "Sikarugir container ready"))
            updateStep(
                .downloadEngine,
                status: .completed(detail: shortWineVersionLabel + " · DXMT")
            )
            updateStep(
                .assembleWrapper,
                status: wrapperInspection.hasPrefix
                    ? .completed(detail: "Windows environment ready")
                    : .pending
            )
        } else {
            updateStep(.downloadTemplate, status: .pending)
            updateStep(.downloadEngine, status: .pending)
            updateStep(.assembleWrapper, status: .pending)
        }

        updateStep(
            .installVCRuntime,
            status: wrapperInspection.hasVCRuntime
                ? .completed(detail: "Visual C++ 2022 installed")
                : .pending
        )

        if wrapperInspection.hasHoYoPlay {
            updateStep(.installHoYoPlay, status: .completed(detail: "HoYoPlay ready"))
        } else if wrapperInspection.exists && wrapperInspection.hasPrefix {
            updateStep(
                .installHoYoPlay,
                status: .waitingForUser(
                    detail: "Download or select the official HoYoPlay installer (.exe)"
                )
            )
        } else {
            updateStep(.installHoYoPlay, status: .pending)
        }
    }
}

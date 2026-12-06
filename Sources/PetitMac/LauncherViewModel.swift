import AppKit
import Foundation
import Observation
import PetitMacCore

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
    var errorBanner: String?

    var enableMetalHUD = false
    var enableMSync = true

    private let inspector = WrapperInspector()
    private let orchestrator = SetupOrchestrator()
    private var activeTask: Task<Void, Never>?
    private var gameTask: Task<Void, Never>?

    init() {
        self.systemStatus = inspector.inspectSystem()
        self.wrapperInspection = inspector.inspectManagedWrapper()
        self.steps = SetupStepID.allCases.map { SetupStepState(id: $0) }
        self.detectedInstallerURL = inspector.detectInstallerInDownloads()
        syncSettingsFromInspection()
        syncStepsFromInspection()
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
            return "Playing"
        }
        if isUpdatingEngine {
            return "Updating Engine"
        }
        if let active = activeStep {
            return active.id.title
        }
        if isReadyToPlay {
            return "Ready to Play"
        }
        return "Ready to Install"
    }

    var subheadlineStatus: String {
        if isGameRunning {
            return "Wine 11 · DXMT · MSync"
        }
        if isUpdatingEngine, let text = updateStatusText {
            return text
        }
        if let active = activeStep {
            switch active.status {
            case .inProgress(_, let detail),
                .waitingForUser(let detail),
                .completed(let detail):
                return detail
            case .failed(let message):
                return message
            case .pending:
                return active.id.subtitle
            }
        }
        if isReadyToPlay {
            return wrapperInspection.wineVersion ?? "Wine 11 · DXMT · MSync"
        }
        return "Automatic Wine 11 + DXMT setup"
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

    func resetManagedInstallation() {
        guard !isBusy && !isGameRunning else { return }
        let managedURL = LauncherConfiguration.managedWrapperURL()
        let cacheURL = LauncherConfiguration.cacheDirectoryURL()
        try? FileManager.default.removeItem(at: managedURL)
        try? FileManager.default.removeItem(at: cacheURL)
        wrapperInspection = inspector.inspectManagedWrapper()
        errorBanner = nil
        syncSettingsFromInspection()
        syncStepsFromInspection()
        appendLog(.info, "PetitMac installation and cache reset.")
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
                appendLog(.warning, "Update cancelled.")
            } catch {
                isUpdatingEngine = false
                updateStatusText = nil
                errorBanner = error.localizedDescription
                appendLog(.error, error.localizedDescription)
            }
        }
    }

    func startAutomatedSetup(forceRebuild: Bool = false) {
        guard !isBusy else { return }
        errorBanner = nil
        isWorking = true

        let targetURL = LauncherConfiguration.managedWrapperURL()

        if forceRebuild {
            steps = SetupStepID.allCases.map { SetupStepState(id: $0) }
        }

        let callbacks = makeCallbacks()
        let orchestrator = self.orchestrator

        activeTask = Task {
            do {
                let result = try await orchestrator.prepareWrapper(
                    at: targetURL,
                    forceRebuild: forceRebuild,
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
                errorBanner = error.localizedDescription
                appendLog(.error, error.localizedDescription)
                isWorking = false
            }
        }
    }

    func installRosetta() {
        guard !isBusy else { return }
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
            } catch {
                errorBanner = error.localizedDescription
                updateStep(.systemCheck, status: .failed(message: error.localizedDescription))
                appendLog(.error, error.localizedDescription)
                isWorking = false
            }
        }
    }

    func runHoYoPlayInstaller(installerURL: URL) {
        guard !isBusy else { return }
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
                errorBanner = error.localizedDescription
                appendLog(.error, error.localizedDescription)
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
                appendLog(.info, "Session exited cleanly.")
            } catch {
                isGameRunning = false
                errorBanner = error.localizedDescription
                appendLog(.error, error.localizedDescription)
            }
        }
    }

    func stopGame() {
        let targetURL = wrapperInspection.wrapperURL
        let orchestrator = self.orchestrator
        let onLog = makeLogHandler()
        gameTask?.cancel()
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
        enableMetalHUD = enabled
        persistCurrentSettings(
            logMessage: enabled
                ? "Metal Performance HUD enabled."
                : "Metal Performance HUD disabled."
        )
    }

    func updateMSync(_ enabled: Bool) {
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
        let content = logs.map { "[\($0.level.rawValue.uppercased())] \($0.message)" }
            .joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(content, forType: .string)
    }

    func bringMainWindowToFront() {
        NSApp.activate(ignoringOtherApps: true)
        if let mainWindow = NSApp.windows.first(where: { $0.canBecomeMain }) {
            mainWindow.makeKeyAndOrderFront(nil)
        }
    }

    private func persistCurrentSettings(logMessage: String) {
        guard wrapperInspection.exists else { return }
        do {
            var settings =
                try WrapperPlistManager.readSettings(wrapperURL: wrapperInspection.wrapperURL)
            settings.enableMetalHUD = enableMetalHUD
            settings.enableMSync = enableMSync
            settings.enableD3DMetal = false
            settings.enableDXVK = false
            try WrapperPlistManager.applySettings(settings, to: wrapperInspection.wrapperURL)
            wrapperInspection = inspector.inspectWrapper(at: wrapperInspection.wrapperURL)
            appendLog(.info, logMessage)
        } catch {
            errorBanner = error.localizedDescription
            appendLog(.error, error.localizedDescription)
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
            onDownloadProgress: { _, _ in },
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
            updateStep(.downloadTemplate, status: .completed(detail: "Sikarugir template ready"))
            updateStep(
                .downloadEngine,
                status: .completed(detail: wrapperInspection.wineVersion ?? "Wine 11 · DXMT")
            )
            updateStep(
                .assembleWrapper,
                status: wrapperInspection.hasPrefix
                    ? .completed(detail: "Windows 10 prefix · DXMT + MSync")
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
                ? .completed(detail: "vcruntime140.dll installed")
                : .pending
        )

        if wrapperInspection.hasHoYoPlay {
            updateStep(.installHoYoPlay, status: .completed(detail: "HoYoPlay linked and ready"))
        } else {
            updateStep(.installHoYoPlay, status: .pending)
        }
    }
}

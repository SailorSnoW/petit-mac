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
    var isCheckingUpdates = false
    var isUpdatingEngine = false
    var updateProgress: Double = 0
    var updateStatusText: String?
    var availableEngineUpdate: UpstreamArtifact?

    var isLogsSheetPresented = false
    var isSettingsPopoverPresented = false
    var isFileImporterPresented = false
    var errorBanner: String?

    var enableMetalHUD = false
    var enableMSync = true

    private let inspector = WrapperInspector()
    private let orchestrator = SetupOrchestrator()
    private let updateChecker = ReleaseUpdateChecker()
    private var activeTask: Task<Void, Never>?
    private var gameTask: Task<Void, Never>?

    init() {
        self.systemStatus = inspector.inspectSystem()
        self.wrapperInspection = inspector.discoverPreferredWrapper()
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
        "\(Int((overallProgress * 100).rounded())) %"
    }

    var isReadyToPlay: Bool {
        wrapperInspection.isReadyToLaunch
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
            return "En jeu"
        }
        if isUpdatingEngine {
            return "Mise à jour du moteur"
        }
        if let active = activeStep {
            return active.id.title
        }
        if isReadyToPlay {
            return "Prêt à jouer"
        }
        return "Prêt à installer"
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
        return "Configuration automatique Wine 11 + DXMT"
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

    var hasSikarugirWrapper: Bool {
        FileManager.default.fileExists(atPath: LauncherConfiguration.sikarugirWrapperURL().path)
    }

    var isUsingSikarugirWrapper: Bool {
        wrapperInspection.wrapperURL.standardizedFileURL
            == LauncherConfiguration.sikarugirWrapperURL().standardizedFileURL
    }

    func refreshState() {
        systemStatus = inspector.inspectSystem()
        wrapperInspection = inspector.inspectWrapper(at: wrapperInspection.wrapperURL)
        detectedInstallerURL = inspector.detectInstallerInDownloads()
        syncSettingsFromInspection()
        if !isBusy {
            syncStepsFromInspection()
        }
    }

    func switchWrapperTarget(useManaged: Bool) {
        guard !isBusy && !isGameRunning else { return }
        let targetURL =
            useManaged
            ? LauncherConfiguration.managedWrapperURL()
            : LauncherConfiguration.sikarugirWrapperURL()
        wrapperInspection = inspector.inspectWrapper(at: targetURL)
        availableEngineUpdate = nil
        syncSettingsFromInspection()
        syncStepsFromInspection()
        appendLog(.info, "Wrapper sélectionné : \(targetURL.path)")
    }

    func resetManagedInstallation() {
        guard !isBusy && !isGameRunning else { return }
        let managedURL = LauncherConfiguration.managedWrapperURL()
        let cacheURL = LauncherConfiguration.cacheDirectoryURL()
        try? FileManager.default.removeItem(at: managedURL)
        try? FileManager.default.removeItem(at: cacheURL)
        wrapperInspection = inspector.inspectWrapper(at: managedURL)
        availableEngineUpdate = nil
        errorBanner = nil
        syncSettingsFromInspection()
        syncStepsFromInspection()
        appendLog(.info, "Installation et cache PetitMac réinitialisés.")
    }

    func checkForUpdates() {
        guard isReadyToPlay, !isCheckingUpdates, !isBusy else { return }
        isCheckingUpdates = true
        let installedVersion = wrapperInspection.wineVersion
        let checker = self.updateChecker

        Task {
            do {
                let result = try await checker.checkForEngineUpdate(
                    installedWineVersion: installedVersion
                )
                availableEngineUpdate = result.isUpdateAvailable ? result.latestArtifact : nil
                isCheckingUpdates = false
                if result.isUpdateAvailable {
                    appendLog(
                        .info,
                        "Mise à jour moteur disponible : \(result.latestArtifact.name)"
                    )
                } else {
                    appendLog(
                        .info,
                        "Moteur à jour (\(result.latestArtifact.version))."
                    )
                }
            } catch {
                isCheckingUpdates = false
                appendLog(.warning, "Vérification des mises à jour : \(error.localizedDescription)")
            }
        }
    }

    func installEngineUpdate() {
        guard let artifact = availableEngineUpdate, !isBusy, !isGameRunning else { return }
        errorBanner = nil
        isUpdatingEngine = true
        updateProgress = 0
        updateStatusText = "Préparation de la mise à jour…"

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
                availableEngineUpdate = nil
                isUpdatingEngine = false
                updateStatusText = nil
                syncStepsFromInspection()
            } catch is CancellationError {
                isUpdatingEngine = false
                updateStatusText = nil
                appendLog(.warning, "Mise à jour annulée.")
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

        let targetURL =
            forceRebuild
            ? LauncherConfiguration.managedWrapperURL()
            : wrapperInspection.wrapperURL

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
                        "Installeur détecté dans Téléchargements : \(installer.lastPathComponent)"
                    )
                }
            } catch is CancellationError {
                appendLog(.warning, "Installation annulée.")
                isWorking = false
                refreshState()
            } catch let error as DownloadError where error.isCancelled {
                appendLog(.warning, "Téléchargement annulé.")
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
            status: .inProgress(progress: 0.4, detail: "Installation de Rosetta 2…")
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
                appendLog(.warning, "Installation HoYoPlay annulée.")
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
                appendLog(.info, "Session terminée proprement.")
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
                ? "Metal Performance HUD activé."
                : "Metal Performance HUD désactivé."
        )
    }

    func updateMSync(_ enabled: Bool) {
        enableMSync = enabled
        persistCurrentSettings(
            logMessage: enabled ? "MSync activé." : "MSync désactivé."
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
                    message: "macOS 14.6+ requis (détecté : \(systemStatus.macOSVersion))"
                )
            )
        } else {
            updateStep(
                .systemCheck,
                status: .waitingForUser(detail: "Rosetta 2 requis sur Apple Silicon")
            )
        }

        if wrapperInspection.exists && wrapperInspection.wineVersion != nil {
            updateStep(.downloadTemplate, status: .completed(detail: "Template Sikarugir prêt"))
            updateStep(
                .downloadEngine,
                status: .completed(detail: wrapperInspection.wineVersion ?? "Wine 11 · DXMT")
            )
            updateStep(
                .assembleWrapper,
                status: wrapperInspection.hasPrefix
                    ? .completed(detail: "Préfixe Windows 10 · DXMT + MSync")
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
                ? .completed(detail: "vcruntime140.dll installé")
                : .pending
        )

        if wrapperInspection.hasHoYoPlay {
            updateStep(.installHoYoPlay, status: .completed(detail: "HoYoPlay lié et prêt"))
        } else if wrapperInspection.exists && wrapperInspection.hasPrefix {
            updateStep(
                .installHoYoPlay,
                status: .waitingForUser(detail: "Sélectionne l'installeur officiel HoYoPlay (.exe)")
            )
        } else {
            updateStep(.installHoYoPlay, status: .pending)
        }
    }
}

private extension DownloadError {
    var isCancelled: Bool {
        if case .cancelled = self { return true }
        return false
    }
}

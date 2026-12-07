import Foundation
import Observation
import PetitMacCore
import Sparkle

/// Coordinates Sparkle 2 launcher updates while safeguarding active game sessions and downloads.
@MainActor
@Observable
final class AppUpdaterController {
    private(set) var isAvailable: Bool
    private(set) var canCheckForUpdates = false
    private(set) var pendingUpdateVersion: String?
    var automaticallyChecksForUpdates: Bool {
        didSet {
            guard isAvailable, let updater = controller?.updater else { return }
            if updater.automaticallyChecksForUpdates != automaticallyChecksForUpdates {
                updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
            }
        }
    }

    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var delegateProxy: UpdaterDelegateProxy?
    @ObservationIgnored private var canCheckObservation: NSKeyValueObservation?
    @ObservationIgnored private var pendingInstallHandler: (() -> Void)?
    @ObservationIgnored private weak var viewModel: LauncherViewModel?

    var hasPendingRelaunch: Bool {
        pendingUpdateVersion != nil && pendingInstallHandler != nil
    }

    init(
        configuration: SparkleBundleConfiguration? = .resolve()
    ) {
        guard configuration != nil else {
            self.isAvailable = false
            self.automaticallyChecksForUpdates = false
            return
        }

        let proxy = UpdaterDelegateProxy()
        let updaterController = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: proxy,
            userDriverDelegate: nil
        )

        self.isAvailable = true
        self.automaticallyChecksForUpdates = updaterController.updater.automaticallyChecksForUpdates
        self.canCheckForUpdates = updaterController.updater.canCheckForUpdates
        self.delegateProxy = proxy
        self.controller = updaterController

        proxy.owner = self

        self.canCheckObservation = updaterController.updater.observe(
            \.canCheckForUpdates,
            options: [.initial, .new]
        ) { [weak self] _, change in
            let canCheck = change.newValue ?? false
            Task { @MainActor [weak self] in
                self?.canCheckForUpdates = canCheck
            }
        }
    }

    func attach(to viewModel: LauncherViewModel) {
        self.viewModel = viewModel
    }

    func checkForUpdates() {
        guard isAvailable, let controller else { return }
        if let viewModel, viewModel.isGameRunning || viewModel.isBusy {
            viewModel.appendLog(
                .info,
                "Finish active game sessions or downloads before installing a launcher update."
            )
            return
        }
        controller.checkForUpdates(nil)
    }

    func installPendingUpdateNow() {
        guard let handler = pendingInstallHandler else { return }
        if let viewModel, viewModel.isGameRunning || viewModel.isBusy {
            viewModel.appendLog(
                .warning,
                "Cannot restart for launcher update while Petit Planet or a download is active."
            )
            return
        }
        pendingInstallHandler = nil
        pendingUpdateVersion = nil
        viewModel?.prepareForTermination()
        handler()
    }

    // MARK: - Delegate Callbacks

    fileprivate func shouldPostponeRelaunch(
        for item: SUAppcastItem,
        installHandler: @escaping () -> Void
    ) -> Bool {
        guard let viewModel, viewModel.isGameRunning || viewModel.isBusy else {
            return false
        }
        pendingInstallHandler = installHandler
        pendingUpdateVersion = item.displayVersionString
        viewModel.appendLog(
            .info,
            "Postponed launcher update to v\(item.displayVersionString) until active session finishes."
        )
        return true
    }

    fileprivate func willRelaunchForUpdate() {
        viewModel?.appendLog(.info, "Relaunching Petit Mac to apply launcher update.")
        viewModel?.prepareForTermination()
    }

    fileprivate func didFindValidUpdate(_ item: SUAppcastItem) {
        viewModel?.appendLog(
            .info,
            "Launcher update available: v\(item.displayVersionString) (build \(item.versionString))."
        )
    }

    fileprivate func didAbortWithError(_ error: any Error) {
        let nsError = error as NSError
        if nsError.domain == SUSparkleErrorDomain,
            nsError.code == SUError.noUpdateError.rawValue
                || nsError.code == SUError.installationCanceledError.rawValue
        {
            return
        }
        viewModel?.appendLog(
            .warning,
            "Launcher update check did not complete: \(error.localizedDescription)"
        )
    }
}

private final class UpdaterDelegateProxy: NSObject, SPUUpdaterDelegate {
    weak var owner: AppUpdaterController?

    func updater(
        _ updater: SPUUpdater,
        shouldPostponeRelaunchForUpdate item: SUAppcastItem,
        untilInvokingBlock installHandler: @escaping () -> Void
    ) -> Bool {
        MainActor.assumeIsolated {
            owner?.shouldPostponeRelaunch(for: item, installHandler: installHandler) ?? false
        }
    }

    func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        MainActor.assumeIsolated {
            owner?.willRelaunchForUpdate()
        }
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        MainActor.assumeIsolated {
            owner?.didFindValidUpdate(item)
        }
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
        MainActor.assumeIsolated {
            owner?.didAbortWithError(error)
        }
    }
}

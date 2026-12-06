import PetitMacCore
import SwiftUI
import UniformTypeIdentifiers

struct MainWindowView: View {
    @Bindable var viewModel: LauncherViewModel
    @State private var isDropTargeted = false

    var body: some View {
        ZStack {
            LauncherBackdrop()

            AdaptiveGlassContainer(spacing: 14) {
                VStack(spacing: 14) {
                    headerRow

                    if let error = viewModel.errorBanner {
                        errorBannerView(error)
                    }

                    if viewModel.isReadyToPlay {
                        readyCard
                    } else {
                        setupStepsCard
                        if shouldShowHoYoPlayCard {
                            hoyoPlayCard
                        }
                    }

                    Spacer(minLength: 0)

                    actionBar

                    Text(
                        "Lanceur communautaire non officiel (GPL-3.0) · Sans affiliation avec HoYoverse"
                    )
                    .font(.caption2)
                    .foregroundStyle(PetitStyle.inkSecondary.opacity(0.75))
                }
                .padding(20)
            }
        }
        .preferredColorScheme(.dark)
        .frame(minWidth: 540, idealWidth: 560, minHeight: 470, idealHeight: 500)
        .task {
            if viewModel.isReadyToPlay {
                viewModel.checkForUpdates()
            }
        }
        .sheet(isPresented: $viewModel.isLogsSheetPresented) {
            LogsSheetView(viewModel: viewModel)
        }
        .fileImporter(
            isPresented: $viewModel.isFileImporterPresented,
            allowedContentTypes: [UTType(filenameExtension: "exe") ?? .data],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                viewModel.runHoYoPlayInstaller(installerURL: url)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: viewModel.overallProgress)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: viewModel.isBusy)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: viewModel.isReadyToPlay)
    }

    private var shouldShowHoYoPlayCard: Bool {
        !viewModel.isReadyToPlay
            && viewModel.wrapperInspection.exists
            && viewModel.wrapperInspection.hasPrefix
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("✦")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(PetitStyle.starGold)
                Text("Petit Planet")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.inkPrimary)
                statusBadge
            }

            Spacer()

            HStack(spacing: 8) {
                Button {
                    viewModel.isLogsSheetPresented = true
                } label: {
                    Image(systemName: "terminal")
                        .foregroundStyle(PetitStyle.inkPrimary)
                }
                .adaptiveGlassButton()
                .help("Logs en direct (⌘⇧L)")

                Button {
                    viewModel.isSettingsPopoverPresented.toggle()
                } label: {
                    Image(systemName: "gearshape.fill")
                        .foregroundStyle(PetitStyle.inkPrimary)
                }
                .adaptiveGlassButton()
                .help("Options")
                .popover(isPresented: $viewModel.isSettingsPopoverPresented, arrowEdge: .bottom) {
                    SettingsPopoverView(viewModel: viewModel)
                }
            }
        }
    }

    private var statusBadge: some View {
        let color: Color =
            if viewModel.isGameRunning {
                PetitStyle.meadowGreen
            } else if viewModel.isBusy {
                PetitStyle.starGold
            } else if viewModel.isReadyToPlay {
                PetitStyle.meadowGreen
            } else {
                PetitStyle.starseaBlue
            }

        let label =
            if viewModel.isGameRunning {
                "En jeu"
            } else if viewModel.isUpdatingEngine {
                "Mise à jour"
            } else if viewModel.isWorking {
                "Installation"
            } else if viewModel.isReadyToPlay {
                "Prêt"
            } else {
                "macOS"
            }

        return HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.caption2.weight(.bold))
                .foregroundStyle(PetitStyle.inkPrimary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .adaptiveGlassCapsule(tint: color.opacity(0.22), borderColor: color.opacity(0.45))
    }

    private func errorBannerView(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(PetitStyle.coral)
            Text(message)
                .font(.caption)
                .foregroundStyle(PetitStyle.inkPrimary)
                .lineLimit(2)
            Spacer()
            Button {
                viewModel.errorBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .adaptiveGlassCard(
            cornerRadius: 14,
            tint: PetitStyle.coral.opacity(0.22),
            borderColor: PetitStyle.coral.opacity(0.5)
        )
    }

    private var readyCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(
                    systemName: viewModel.isGameRunning ? "play.circle.fill" : "checkmark.seal.fill"
                )
                .font(.system(size: 28))
                .foregroundStyle(PetitStyle.meadowGreen)

                VStack(alignment: .leading, spacing: 3) {
                    Text(viewModel.isGameRunning ? "Petit Planet est en cours" : "Prêt à lancer")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(PetitStyle.inkPrimary)
                    Text(
                        "\(viewModel.wrapperInspection.wineVersion ?? "Wine 11") · DXMT · \(viewModel.enableMSync ? "MSync" : "ESync")"
                    )
                    .font(.caption)
                    .foregroundStyle(PetitStyle.inkSecondary)
                }

                Spacer()
            }

            Divider().opacity(0.3)

            if viewModel.isUpdatingEngine {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(viewModel.updateStatusText ?? "Mise à jour du moteur…")
                            .font(.caption)
                            .foregroundStyle(PetitStyle.inkSecondary)
                        Spacer()
                        Text(viewModel.overallPercentText)
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(PetitStyle.starGold)
                    }
                    ProgressView(value: viewModel.updateProgress)
                        .tint(PetitStyle.starGold)
                }
            } else if let update = viewModel.availableEngineUpdate {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .foregroundStyle(PetitStyle.starGold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mise à jour moteur disponible")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PetitStyle.inkPrimary)
                        Text("Wine Sikarugir \(update.version) · préfixe et jeu conservés")
                            .font(.caption2)
                            .foregroundStyle(PetitStyle.inkSecondary)
                    }
                    Spacer()
                    Button("Mettre à jour") {
                        viewModel.installEngineUpdate()
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .disabled(viewModel.isGameRunning)
                }
            } else {
                HStack {
                    Text(
                        viewModel.isCheckingUpdates
                            ? "Vérification des mises à jour…"
                            : "Moteur Wine + DXMT à jour"
                    )
                    .font(.caption)
                    .foregroundStyle(PetitStyle.inkSecondary)
                    Spacer()
                    Button("Vérifier") {
                        viewModel.checkForUpdates()
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .disabled(viewModel.isCheckingUpdates || viewModel.isGameRunning)
                }
            }
        }
        .padding(18)
        .adaptiveGlassCard(cornerRadius: 20, tint: PetitStyle.surface.opacity(0.32))
    }

    private var setupStepsCard: some View {
        VStack(spacing: 8) {
            ForEach(viewModel.steps) { step in
                StepRowView(step: step)
            }
        }
        .padding(14)
        .adaptiveGlassCard(cornerRadius: 20, tint: PetitStyle.surface.opacity(0.3))
    }

    private var hoyoPlayCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Installeur HoYoPlay (.exe)")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.inkPrimary)
                Spacer()
                Button("hoyoplay.hoyoverse.com") {
                    viewModel.openHoYoPlayPortal()
                }
                .adaptiveGlassButton()
                .controlSize(.small)
            }

            HStack(spacing: 8) {
                if let detected = viewModel.detectedInstallerURL {
                    Button {
                        viewModel.runHoYoPlayInstaller(installerURL: detected)
                    } label: {
                        Label("Utiliser \(detected.lastPathComponent)", systemImage: "sparkles")
                    }
                    .adaptiveGlassProminentButton()
                    .tint(PetitStyle.starAmber)
                    .controlSize(.small)
                    .disabled(viewModel.isBusy)
                }

                Button("Choisir un .exe…") {
                    viewModel.isFileImporterPresented = true
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .disabled(viewModel.isBusy)

                Spacer()

                Text("ou déposer ici")
                    .font(.caption2)
                    .foregroundStyle(PetitStyle.inkSecondary)
            }
        }
        .padding(14)
        .adaptiveGlassCard(
            cornerRadius: 16,
            tint: isDropTargeted
                ? PetitStyle.starGold.opacity(0.28) : PetitStyle.starAmber.opacity(0.14),
            borderColor: isDropTargeted ? PetitStyle.starGold : PetitStyle.starAmber.opacity(0.45)
        )
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.pathExtension.lowercased() == "exe" else { return }
                Task { @MainActor in
                    viewModel.runHoYoPlayInstaller(installerURL: url)
                }
            }
            return true
        }
    }

    private var actionBar: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(viewModel.headlineStatus)
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(PetitStyle.inkPrimary)
                    if viewModel.isBusy || !viewModel.isReadyToPlay {
                        Text(viewModel.overallPercentText)
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(PetitStyle.starGold)
                    }
                }

                if viewModel.isBusy || !viewModel.isReadyToPlay {
                    ProgressView(value: viewModel.overallProgress)
                        .tint(PetitStyle.starGold)
                        .progressViewStyle(.linear)
                } else {
                    Text(viewModel.subheadlineStatus)
                        .font(.caption)
                        .foregroundStyle(PetitStyle.inkSecondary)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 8) {
                if !viewModel.systemStatus.isRosettaInstalled
                    && viewModel.systemStatus.isAppleSilicon
                {
                    Button("Rosetta 2") {
                        viewModel.installRosetta()
                    }
                    .adaptiveGlassButton()
                }

                if viewModel.isBusy {
                    Button("Annuler", role: .destructive) {
                        viewModel.cancelCurrentTask()
                    }
                    .adaptiveGlassButton()
                }

                primaryActionButton
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .adaptiveGlassCard(cornerRadius: 22, tint: PetitStyle.surface.opacity(0.38))
    }

    @ViewBuilder
    private var primaryActionButton: some View {
        if viewModel.isGameRunning {
            Button {
                viewModel.stopGame()
            } label: {
                Label("Arrêter", systemImage: "stop.fill")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
            }
            .adaptiveGlassProminentButton()
            .tint(PetitStyle.coral)
        } else if viewModel.isReadyToPlay {
            Button {
                viewModel.launchGame()
            } label: {
                Label("Lancer", systemImage: "play.fill")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.ctaInk)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 4)
            }
            .adaptiveGlassProminentButton()
            .tint(PetitStyle.starGold)
            .disabled(viewModel.isBusy)
        } else if shouldShowHoYoPlayCard, let installer = viewModel.detectedInstallerURL {
            Button {
                viewModel.runHoYoPlayInstaller(installerURL: installer)
            } label: {
                Label("Installer HoYoPlay", systemImage: "arrow.down.app.fill")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.ctaInk)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
            }
            .adaptiveGlassProminentButton()
            .tint(PetitStyle.starGold)
            .disabled(viewModel.isBusy)
        } else {
            Button {
                viewModel.startAutomatedSetup()
            } label: {
                Label(
                    viewModel.isWorking ? "Installation…" : "Installer",
                    systemImage: viewModel.isWorking ? "hourglass" : "arrow.down.circle.fill"
                )
                .font(.system(.headline, design: .rounded, weight: .bold))
                .foregroundStyle(PetitStyle.ctaInk)
                .padding(.horizontal, 18)
                .padding(.vertical, 4)
            }
            .adaptiveGlassProminentButton()
            .tint(PetitStyle.starGold)
            .disabled(viewModel.isBusy)
        }
    }
}

private struct StepRowView: View {
    let step: SetupStepState

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                iconView
                    .frame(width: 18, height: 18)

                Text(step.id.title)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(PetitStyle.inkPrimary)

                Spacer()

                Text(detailText)
                    .font(.caption2)
                    .foregroundStyle(detailColor)
                    .lineLimit(1)
            }

            if case .inProgress(let progress, _) = step.status {
                if let progress {
                    ProgressView(value: progress)
                        .tint(PetitStyle.starGold)
                        .progressViewStyle(.linear)
                } else {
                    ProgressView()
                        .tint(PetitStyle.starGold)
                        .progressViewStyle(.linear)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    step.status.isInProgress
                        ? PetitStyle.starGold.opacity(0.14)
                        : PetitStyle.surfaceTint.opacity(0.38)
                )
        )
    }

    @ViewBuilder
    private var iconView: some View {
        switch step.status {
        case .pending:
            Image(systemName: step.id.systemImage)
                .font(.caption)
                .foregroundStyle(PetitStyle.inkSecondary)
        case .inProgress:
            ProgressView()
                .controlSize(.mini)
        case .waitingForUser:
            Image(systemName: "hand.tap.fill")
                .font(.caption)
                .foregroundStyle(PetitStyle.starAmber)
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(PetitStyle.meadowGreen)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .font(.caption)
                .foregroundStyle(PetitStyle.coral)
        }
    }

    private var detailText: String {
        switch step.status {
        case .pending:
            "En attente"
        case .inProgress(_, let detail),
            .waitingForUser(let detail),
            .completed(let detail):
            detail
        case .failed(let message):
            message
        }
    }

    private var detailColor: Color {
        switch step.status {
        case .failed:
            PetitStyle.coral
        case .waitingForUser:
            PetitStyle.starAmber
        case .inProgress:
            PetitStyle.starGold
        default:
            PetitStyle.inkSecondary
        }
    }
}

private struct SettingsPopoverView: View {
    @Bindable var viewModel: LauncherViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Options")
                .font(.system(.headline, design: .rounded, weight: .bold))

            Text(viewModel.wrapperInspection.wrapperURL.path)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .lineLimit(2)

            if viewModel.hasSikarugirWrapper {
                Picker(
                    "Source",
                    selection: Binding(
                        get: { !viewModel.isUsingSikarugirWrapper },
                        set: { viewModel.switchWrapperTarget(useManaged: $0) }
                    )
                ) {
                    Text("PetitMac").tag(true)
                    Text("Sikarugir").tag(false)
                }
                .pickerStyle(.segmented)
                .disabled(viewModel.isBusy || viewModel.isGameRunning)
            }

            Divider()

            Toggle(
                "Metal Performance HUD (FPS)",
                isOn: Binding(
                    get: { viewModel.enableMetalHUD },
                    set: { viewModel.updateMetalHUD($0) }
                )
            )
            .disabled(!viewModel.wrapperInspection.exists || viewModel.isBusy)

            Toggle(
                "MSync",
                isOn: Binding(
                    get: { viewModel.enableMSync },
                    set: { viewModel.updateMSync($0) }
                )
            )
            .disabled(!viewModel.wrapperInspection.exists || viewModel.isBusy)

            Divider()

            HStack(spacing: 8) {
                Button {
                    viewModel.revealWrapperInFinder()
                } label: {
                    Label("Finder", systemImage: "folder")
                }
                .adaptiveGlassButton()
                .controlSize(.small)

                Button {
                    viewModel.refreshState()
                } label: {
                    Label("Actualiser", systemImage: "arrow.clockwise")
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .disabled(viewModel.isBusy)
            }

            Button(role: .destructive) {
                viewModel.resetManagedInstallation()
                viewModel.isSettingsPopoverPresented = false
            } label: {
                Label("Réinitialiser PetitMac", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .adaptiveGlassButton()
            .controlSize(.small)
            .disabled(viewModel.isBusy || viewModel.isGameRunning)
        }
        .padding(16)
        .frame(width: 280)
    }
}

private struct LogsSheetView: View {
    @Bindable var viewModel: LauncherViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label("Logs", systemImage: "terminal")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                Spacer()
                Button("Copier") {
                    viewModel.copyLogsToPasteboard()
                }
                .adaptiveGlassButton()
                Button("Effacer") {
                    viewModel.clearLogs()
                }
                .adaptiveGlassButton()
                Button("Fermer") {
                    dismiss()
                }
                .adaptiveGlassProminentButton()
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        if viewModel.logs.isEmpty {
                            Text("Aucun log pour le moment.")
                                .foregroundStyle(.secondary)
                                .font(.caption)
                                .padding()
                        } else {
                            ForEach(viewModel.logs) { entry in
                                Text("[\(entry.level.rawValue.uppercased())] \(entry.message)")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(color(for: entry.level))
                                    .textSelection(.enabled)
                                    .id(entry.id)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                }
                .background(.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 12))
                .onChange(of: viewModel.logs.count) { _, _ in
                    if let last = viewModel.logs.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
        .padding(20)
        .frame(minWidth: 520, minHeight: 340)
    }

    private func color(for level: LogEntry.Level) -> Color {
        switch level {
        case .info:
            PetitStyle.inkPrimary
        case .command:
            PetitStyle.starseaBlue
        case .warning:
            PetitStyle.starAmber
        case .error:
            PetitStyle.coral
        }
    }
}

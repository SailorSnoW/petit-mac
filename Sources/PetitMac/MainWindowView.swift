import PetitMacCore
import SwiftUI
import UniformTypeIdentifiers

struct MainWindowView: View {
    @Bindable var viewModel: LauncherViewModel
    @State private var isDropTargeted = false

    private var palette: PetitPalette {
        viewModel.theme.palette
    }

    var body: some View {
        ZStack {
            StorybookPlanetStage(theme: viewModel.theme)

            VStack(spacing: 0) {
                topBar
                    .padding(.top, 14)
                    .padding(.horizontal, 24)

                Spacer(minLength: 10)

                HStack(alignment: .center, spacing: 24) {
                    leftLauncherColumn
                        .frame(maxWidth: 560, alignment: .leading)

                    Spacer(minLength: 40)
                }
                .padding(.horizontal, 28)

                Spacer(minLength: 14)

                bottomActionDock
                    .padding(.horizontal, 24)
                    .padding(.bottom, 10)

                legalCaption
                    .padding(.bottom, 12)
            }
        }
        .preferredColorScheme(viewModel.theme.colorScheme)
        .frame(minWidth: 880, idealWidth: 940, minHeight: 590, idealHeight: 620)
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
        .animation(.spring(response: 0.42, dampingFraction: 0.84), value: viewModel.overallProgress)
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: viewModel.isWorking)
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: viewModel.isGameRunning)
        .animation(.easeInOut(duration: 0.25), value: viewModel.theme)
    }

    private var shouldShowHoYoPlayCard: Bool {
        !viewModel.isReadyToPlay
            && viewModel.wrapperInspection.exists
            && viewModel.wrapperInspection.hasPrefix
    }

    private var topBar: some View {
        AdaptiveGlassContainer(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Text("✦")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(palette.starGold)
                    Text("Petit Mac")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                    Text("·")
                        .foregroundStyle(palette.inkSecondary)
                    Text("Lanceur non officiel")
                        .font(.caption)
                        .foregroundStyle(palette.inkSecondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .adaptiveGlassCapsule(
                    tint: palette.surface.opacity(0.28),
                    borderColor: palette.border.opacity(0.55)
                )

                Spacer()

                HStack(spacing: 8) {
                    Button {
                        viewModel.toggleTheme()
                    } label: {
                        Label(viewModel.theme.label, systemImage: viewModel.theme.symbolName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.inkPrimary)
                    }
                    .adaptiveGlassButton()
                    .help("Basculer entre Mer Stellaire et Carnet Solaire")

                    Button {
                        viewModel.isLogsSheetPresented = true
                    } label: {
                        Image(systemName: "terminal")
                            .foregroundStyle(palette.inkPrimary)
                    }
                    .adaptiveGlassButton()
                    .help("Logs en direct (⌘⇧L)")

                    Button {
                        viewModel.isSettingsPopoverPresented.toggle()
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .foregroundStyle(palette.inkPrimary)
                    }
                    .adaptiveGlassButton()
                    .help("Options du wrapper")
                    .popover(isPresented: $viewModel.isSettingsPopoverPresented, arrowEdge: .bottom)
                    {
                        SettingsPopoverView(viewModel: viewModel)
                    }
                }
            }
        }
    }

    private var leftLauncherColumn: some View {
        AdaptiveGlassContainer(spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                // Storybook Title Header
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        statusBadge
                        Text("Wine 11 · DXMT · MSync")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .adaptiveGlassCapsule(
                                tint: palette.surfaceTint.opacity(0.32),
                                borderColor: palette.border.opacity(0.5)
                            )
                    }

                    Text("P'tite Planète")
                        .font(.system(size: 38, weight: .heavy, design: .rounded))
                        .foregroundStyle(palette.inkPrimary)

                    Text(
                        "Installe et lance Petit Planet sur macOS Apple Silicon en un clic, propulsé par DXMT natif Metal."
                    )
                    .font(.callout)
                    .foregroundStyle(palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                if let error = viewModel.errorBanner {
                    errorBannerView(error)
                }

                // Compact 2-column 6-step Journey Card (zero scroll)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Carnet d'installation", systemImage: "sparkles")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(palette.inkPrimary)
                        Spacer()
                        Text(viewModel.overallPercentText)
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(palette.starAmber)
                    }

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 10),
                            GridItem(.flexible(), spacing: 10),
                        ],
                        spacing: 10
                    ) {
                        ForEach(viewModel.steps) { step in
                            StepTileView(step: step, palette: palette)
                        }
                    }
                }
                .padding(16)
                .adaptiveGlassCard(
                    cornerRadius: 22,
                    tint: palette.surface.opacity(viewModel.theme == .solarJournal ? 0.55 : 0.25),
                    borderColor: palette.border.opacity(0.65)
                )

                if shouldShowHoYoPlayCard {
                    hoyoPlayInstallerCard
                }
            }
        }
    }

    private var statusBadge: some View {
        let color: Color =
            if viewModel.isGameRunning {
                palette.meadowGreen
            } else if viewModel.isWorking {
                palette.starGold
            } else if viewModel.isReadyToPlay {
                palette.meadowGreen
            } else {
                palette.starseaBlue
            }

        let label =
            if viewModel.isGameRunning {
                "En jeu"
            } else if viewModel.isWorking {
                "Installation"
            } else if viewModel.isReadyToPlay {
                "Prêt"
            } else {
                "Nouvelle installation"
            }

        return HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(label)
                .font(.caption.weight(.bold))
                .foregroundStyle(palette.inkPrimary)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 4)
        .adaptiveGlassCapsule(
            tint: color.opacity(0.24),
            borderColor: color.opacity(0.45)
        )
    }

    private func errorBannerView(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(palette.coral)
            Text(message)
                .font(.caption)
                .foregroundStyle(palette.inkPrimary)
                .lineLimit(2)
            Spacer()
            Button {
                viewModel.errorBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .adaptiveGlassCard(
            cornerRadius: 16,
            tint: palette.coral.opacity(0.22),
            borderColor: palette.coral.opacity(0.55)
        )
    }

    private var hoyoPlayInstallerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Installeur officiel HoYoPlay", systemImage: "arrow.down.app.fill")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Button("Ouvrir hoyoplay.hoyoverse.com") {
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
                        Label(
                            "Utiliser \(detected.lastPathComponent)",
                            systemImage: "sparkles"
                        )
                    }
                    .adaptiveGlassProminentButton()
                    .tint(palette.starAmber)
                    .controlSize(.small)
                    .disabled(viewModel.isWorking)
                }

                Button {
                    viewModel.isFileImporterPresented = true
                } label: {
                    Label("Choisir un .exe…", systemImage: "folder.badge.plus")
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .disabled(viewModel.isWorking)

                Spacer()

                Text("ou glisser-déposer ici")
                    .font(.caption2)
                    .foregroundStyle(palette.inkSecondary)
            }
        }
        .padding(14)
        .adaptiveGlassCard(
            cornerRadius: 18,
            tint: isDropTargeted
                ? palette.starGold.opacity(0.32) : palette.starAmber.opacity(0.16),
            borderColor: isDropTargeted ? palette.starGold : palette.starAmber.opacity(0.5)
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

    private var bottomActionDock: some View {
        AdaptiveGlassContainer(spacing: 14) {
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(viewModel.headlineStatus)
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(palette.inkPrimary)
                        Text("·")
                            .foregroundStyle(palette.inkSecondary)
                        Text(viewModel.subheadlineStatus)
                            .font(.caption)
                            .foregroundStyle(palette.inkSecondary)
                            .lineLimit(1)
                    }

                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(palette.border.opacity(0.45))
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: viewModel.isReadyToPlay
                                            ? [palette.meadowGreen, palette.starGold]
                                            : [palette.starseaBlue, palette.starGold],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(
                                    width: max(
                                        proxy.size.width * viewModel.overallProgress,
                                        viewModel.overallProgress > 0 ? 10 : 0
                                    )
                                )
                        }
                    }
                    .frame(height: 8)
                }

                HStack(spacing: 10) {
                    if !viewModel.systemStatus.isRosettaInstalled
                        && viewModel.systemStatus.isAppleSilicon
                    {
                        Button("Installer Rosetta 2") {
                            viewModel.installRosetta()
                        }
                        .adaptiveGlassButton()
                    }

                    if viewModel.isWorking {
                        Button("Annuler", role: .destructive) {
                            viewModel.cancelCurrentTask()
                        }
                        .adaptiveGlassButton()
                    }

                    primaryLauncherButton
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .adaptiveGlassCard(
                cornerRadius: 26,
                tint: palette.surface.opacity(viewModel.theme == .solarJournal ? 0.65 : 0.34),
                borderColor: palette.border.opacity(0.75)
            )
        }
    }

    @ViewBuilder
    private var primaryLauncherButton: some View {
        if viewModel.isGameRunning {
            Button {
                viewModel.stopGame()
            } label: {
                Label("Arrêter", systemImage: "stop.fill")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
            }
            .adaptiveGlassProminentButton()
            .tint(palette.coral)
        } else if viewModel.isReadyToPlay {
            Button {
                viewModel.launchGame()
            } label: {
                Label("Lancer le jeu", systemImage: "play.fill")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(palette.ctaInk)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 6)
            }
            .adaptiveGlassProminentButton()
            .tint(palette.starGold)
            .disabled(viewModel.isWorking)
        } else if shouldShowHoYoPlayCard, let installer = viewModel.detectedInstallerURL {
            Button {
                viewModel.runHoYoPlayInstaller(installerURL: installer)
            } label: {
                Label("Installer HoYoPlay", systemImage: "arrow.down.app.fill")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(palette.ctaInk)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
            }
            .adaptiveGlassProminentButton()
            .tint(palette.starGold)
            .disabled(viewModel.isWorking)
        } else {
            Button {
                viewModel.startAutomatedSetup()
            } label: {
                Label(
                    viewModel.isWorking ? "Installation…" : "Installer",
                    systemImage: viewModel.isWorking ? "hourglass" : "sparkles"
                )
                .font(.system(.headline, design: .rounded, weight: .bold))
                .foregroundStyle(palette.ctaInk)
                .padding(.horizontal, 24)
                .padding(.vertical, 6)
            }
            .adaptiveGlassProminentButton()
            .tint(palette.starGold)
            .disabled(viewModel.isWorking)
        }
    }

    private var legalCaption: some View {
        Text(
            "Outil open-source non officiel (GPL-3.0) · Sans affiliation avec HoYoverse / Cognosphere · Aucun fichier de jeu ni D3DMetal redistribué"
        )
        .font(.caption2)
        .foregroundStyle(palette.inkSecondary.opacity(0.85))
    }
}

private struct StepTileView: View {
    let step: SetupStepState
    let palette: PetitPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                iconView
                    .frame(width: 20, height: 20)

                Text(step.id.title)
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)

                Spacer(minLength: 2)

                statusTag
            }

            Text(detailText)
                .font(.caption2)
                .foregroundStyle(detailColor)
                .lineLimit(1)

            if case .inProgress(let progress, _) = step.status {
                if let progress {
                    ProgressView(value: progress)
                        .tint(palette.starGold)
                        .progressViewStyle(.linear)
                } else {
                    ProgressView()
                        .tint(palette.starGold)
                        .progressViewStyle(.linear)
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    step.status.isInProgress
                        ? palette.starGold.opacity(0.14)
                        : palette.surfaceTint.opacity(0.42)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    step.status.isInProgress
                        ? palette.starGold.opacity(0.55)
                        : palette.border.opacity(0.45),
                    lineWidth: 1
                )
        )
    }

    @ViewBuilder
    private var iconView: some View {
        switch step.status {
        case .pending:
            Image(systemName: step.id.systemImage)
                .font(.caption)
                .foregroundStyle(palette.inkSecondary)
        case .inProgress:
            ProgressView()
                .controlSize(.mini)
        case .waitingForUser:
            Image(systemName: "hand.tap.fill")
                .font(.caption)
                .foregroundStyle(palette.starAmber)
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(palette.meadowGreen)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .font(.caption)
                .foregroundStyle(palette.coral)
        }
    }

    @ViewBuilder
    private var statusTag: some View {
        switch step.status {
        case .inProgress(let progress, _):
            if let progress {
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.starAmber)
            }
        case .completed:
            Text("✦")
                .font(.caption2.weight(.bold))
                .foregroundStyle(palette.starGold)
        case .waitingForUser:
            Text("Requis")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(palette.starAmber)
        case .failed:
            Text("Erreur")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(palette.coral)
        case .pending:
            EmptyView()
        }
    }

    private var detailText: String {
        switch step.status {
        case .pending:
            step.id.subtitle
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
            palette.coral
        case .waitingForUser:
            palette.starAmber
        default:
            palette.inkSecondary
        }
    }
}

private struct SettingsPopoverView: View {
    @Bindable var viewModel: LauncherViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Options du lanceur")
                .font(.system(.headline, design: .rounded, weight: .bold))

            VStack(alignment: .leading, spacing: 4) {
                Text("Emplacement du wrapper")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(viewModel.wrapperInspection.wrapperURL.path)
                    .font(.caption2.monospaced())
                    .textSelection(.enabled)
                    .lineLimit(2)
            }

            if viewModel.hasSikarugirWrapper {
                Picker(
                    "Source",
                    selection: Binding(
                        get: { !viewModel.isUsingSikarugirWrapper },
                        set: { viewModel.switchWrapperTarget(useManaged: $0) }
                    )
                ) {
                    Text("PetitMac (dédié)").tag(true)
                    Text("Sikarugir existant").tag(false)
                }
                .pickerStyle(.segmented)
                .disabled(viewModel.isWorking || viewModel.isGameRunning)
            }

            Divider()

            Toggle(
                "Metal Performance HUD (FPS)",
                isOn: Binding(
                    get: { viewModel.enableMetalHUD },
                    set: { viewModel.updateMetalHUD($0) }
                )
            )
            .disabled(!viewModel.wrapperInspection.exists || viewModel.isWorking)

            Toggle(
                "MSync (faible latence)",
                isOn: Binding(
                    get: { viewModel.enableMSync },
                    set: { viewModel.updateMSync($0) }
                )
            )
            .disabled(!viewModel.wrapperInspection.exists || viewModel.isWorking)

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
                .disabled(viewModel.isWorking)
            }

            Button(role: .destructive) {
                viewModel.resetManagedInstallation()
                viewModel.isSettingsPopoverPresented = false
            } label: {
                Label("Réinitialiser PetitMac (clean)", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .adaptiveGlassButton()
            .controlSize(.small)
            .disabled(viewModel.isWorking || viewModel.isGameRunning)
        }
        .padding(16)
        .frame(width: 310)
    }
}

private struct LogsSheetView: View {
    @Bindable var viewModel: LauncherViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let palette = viewModel.theme.palette

        VStack(spacing: 12) {
            HStack {
                Label("Logs en direct", systemImage: "terminal")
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
                                    .foregroundStyle(color(for: entry.level, palette: palette))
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
        .frame(minWidth: 560, minHeight: 380)
    }

    private func color(for level: LogEntry.Level, palette: PetitPalette) -> Color {
        switch level {
        case .info:
            palette.inkPrimary
        case .command:
            palette.starseaBlue
        case .warning:
            palette.starAmber
        case .error:
            palette.coral
        }
    }
}

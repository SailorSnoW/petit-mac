import PetitMacCore
import SwiftUI
import UniformTypeIdentifiers

struct MainWindowView: View {
    @Bindable var viewModel: LauncherViewModel
    @State private var isDropTargeted = false

    var body: some View {
        ZStack {
            CosmicBackdrop()

            ScrollView {
                AdaptiveGlassContainer(spacing: 16) {
                    VStack(spacing: 16) {
                        heroCard
                        if let banner = viewModel.errorBanner {
                            errorCard(message: banner)
                        }
                        pipelineCard
                        if shouldShowHoYoPlayDropCard {
                            hoyoPlayCard
                        }
                        settingsCard
                        legalFooter
                    }
                    .padding(20)
                }
            }
        }
        .preferredColorScheme(.dark)
        .frame(minWidth: 660, idealWidth: 720, minHeight: 620, idealHeight: 720)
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
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: viewModel.overallProgress)
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: viewModel.isWorking)
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: viewModel.isGameRunning)
    }

    private var shouldShowHoYoPlayDropCard: Bool {
        !viewModel.isReadyToPlay
            && viewModel.wrapperInspection.exists
            && viewModel.wrapperInspection.hasPrefix
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [CosmicPalette.starlightTeal, CosmicPalette.planetAmber],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 52, height: 52)
                    Image(systemName: viewModel.isGameRunning ? "play.fill" : "sparkles")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("Petit Mac")
                            .font(.title2.weight(.bold))
                        statusPill
                    }
                    Text(viewModel.subheadlineStatus)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer()

                HStack(spacing: 8) {
                    Button {
                        viewModel.showStatusIsland.toggle()
                    } label: {
                        Image(
                            systemName: viewModel.showStatusIsland
                                ? "capsule.tophalf.filled" : "capsule"
                        )
                    }
                    .adaptiveGlassButton()
                    .help(
                        viewModel.showStatusIsland
                            ? "Masquer l'îlot flottant" : "Afficher l'îlot flottant"
                    )

                    Button {
                        viewModel.isLogsSheetPresented = true
                    } label: {
                        Image(systemName: "terminal")
                    }
                    .adaptiveGlassButton()
                    .help("Ouvrir les logs en direct")

                    Button {
                        viewModel.refreshState()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .adaptiveGlassButton()
                    .disabled(viewModel.isWorking)
                    .help("Actualiser l'état")
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(viewModel.headlineStatus)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(viewModel.overallPercentText)
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(CosmicPalette.starlightTeal)
                }

                ProgressView(value: viewModel.overallProgress)
                    .tint(
                        viewModel.isGameRunning
                            ? CosmicPalette.auroraMint : CosmicPalette.starlightTeal
                    )
                    .progressViewStyle(.linear)
            }

            HStack(spacing: 10) {
                primaryActionButton

                if viewModel.isWorking {
                    Button("Annuler", role: .destructive) {
                        viewModel.cancelCurrentTask()
                    }
                    .adaptiveGlassButton()
                } else if viewModel.isReadyToPlay {
                    Button {
                        viewModel.revealWrapperInFinder()
                    } label: {
                        Label("Finder", systemImage: "folder")
                    }
                    .adaptiveGlassButton()
                }

                Spacer()

                if !viewModel.systemStatus.isRosettaInstalled
                    && viewModel.systemStatus.isAppleSilicon
                {
                    Button("Installer Rosetta 2") {
                        viewModel.installRosetta()
                    }
                    .adaptiveGlassButton()
                }
            }
        }
        .padding(20)
        .adaptiveGlassCard(
            cornerRadius: 24,
            tint: viewModel.isGameRunning ? CosmicPalette.auroraMint.opacity(0.18) : nil
        )
    }

    @ViewBuilder
    private var primaryActionButton: some View {
        if viewModel.isGameRunning {
            Button {
                viewModel.stopGame()
            } label: {
                Label("Arrêter le jeu", systemImage: "stop.fill")
                    .frame(minWidth: 160)
            }
            .adaptiveGlassProminentButton()
            .tint(CosmicPalette.coralWarning)
        } else if viewModel.isReadyToPlay {
            Button {
                viewModel.launchGame()
            } label: {
                Label("Lancer Petit Planet", systemImage: "play.fill")
                    .frame(minWidth: 180)
            }
            .adaptiveGlassProminentButton()
            .tint(CosmicPalette.starlightTeal)
            .disabled(viewModel.isWorking)
        } else if shouldShowHoYoPlayDropCard, let installer = viewModel.detectedInstallerURL {
            Button {
                viewModel.runHoYoPlayInstaller(installerURL: installer)
            } label: {
                Label("Installer HoYoPlay", systemImage: "arrow.down.app.fill")
                    .frame(minWidth: 180)
            }
            .adaptiveGlassProminentButton()
            .tint(CosmicPalette.planetAmber)
            .disabled(viewModel.isWorking)
        } else {
            Button {
                viewModel.startAutomatedSetup()
            } label: {
                Label(
                    viewModel.isWorking ? "Installation en cours…" : "Configurer automatiquement",
                    systemImage: viewModel.isWorking ? "hourglass" : "wand.and.stars"
                )
                .frame(minWidth: 210)
            }
            .adaptiveGlassProminentButton()
            .tint(CosmicPalette.starlightTeal)
            .disabled(viewModel.isWorking)
        }
    }

    private var statusPill: some View {
        let color: Color =
            if viewModel.isGameRunning {
                CosmicPalette.auroraMint
            } else if viewModel.isWorking {
                CosmicPalette.planetAmber
            } else if viewModel.isReadyToPlay {
                CosmicPalette.starlightTeal
            } else {
                .secondary
            }

        let label =
            if viewModel.isGameRunning {
                "En jeu"
            } else if viewModel.isWorking {
                "Actif"
            } else if viewModel.isReadyToPlay {
                "Prêt"
            } else {
                "Non configuré"
            }

        return HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(label)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .adaptiveGlassCapsule(tint: color.opacity(0.2))
    }

    private func errorCard(message: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(CosmicPalette.coralWarning)
            Text(message)
                .font(.callout)
                .foregroundStyle(.primary)
            Spacer()
            Button {
                viewModel.errorBanner = nil
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .adaptiveGlassCard(cornerRadius: 16, tint: CosmicPalette.coralWarning.opacity(0.2))
    }

    private var pipelineCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Avancement de l'installation")
                    .font(.headline)
                Spacer()
                Text("DXMT · MSync · Sans D3DMetal")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 8) {
                ForEach(viewModel.steps) { step in
                    StepRowView(step: step)
                }
            }
        }
        .padding(18)
        .adaptiveGlassCard(cornerRadius: 22)
    }

    private var hoyoPlayCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Installeur officiel HoYoPlay", systemImage: "arrow.down.circle.fill")
                    .font(.headline)
                Spacer()
                Button("Télécharger sur hoyoplay.hoyoverse.com") {
                    viewModel.openHoYoPlayPortal()
                }
                .adaptiveGlassButton()
            }

            Text(
                "Pour respecter le droit d'auteur, Petit Mac ne redistribue jamais HoYoPlay. Télécharge l'installeur officiel Windows (.exe) ou dépose-le ci-dessous."
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                if let detected = viewModel.detectedInstallerURL {
                    Button {
                        viewModel.runHoYoPlayInstaller(installerURL: detected)
                    } label: {
                        Label(
                            "Utiliser \(detected.lastPathComponent)",
                            systemImage: "doc.badge.gearshape"
                        )
                    }
                    .adaptiveGlassProminentButton()
                    .tint(CosmicPalette.planetAmber)
                    .disabled(viewModel.isWorking)
                }

                Button {
                    viewModel.isFileImporterPresented = true
                } label: {
                    Label("Choisir un fichier .exe…", systemImage: "folder.badge.plus")
                }
                .adaptiveGlassButton()
                .disabled(viewModel.isWorking)
            }
        }
        .padding(18)
        .adaptiveGlassCard(
            cornerRadius: 22,
            tint: isDropTargeted ? CosmicPalette.starlightTeal.opacity(0.28) : nil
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

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Wrapper & Options natives")
                    .font(.headline)
                Spacer()
                if viewModel.hasSikarugirWrapper {
                    Menu {
                        Button("PetitMac (~/Applications/PetitMac)") {
                            viewModel.switchWrapperTarget(useManaged: true)
                        }
                        Button("Sikarugir existant (~/Applications/Sikarugir)") {
                            viewModel.switchWrapperTarget(useManaged: false)
                        }
                    } label: {
                        Label(
                            viewModel.isUsingSikarugirWrapper
                                ? "Source : Sikarugir" : "Source : PetitMac",
                            systemImage: "chevron.up.chevron.down"
                        )
                        .font(.caption)
                    }
                    .adaptiveGlassButton()
                }
            }

            Text(viewModel.wrapperInspection.wrapperURL.path)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            Divider().opacity(0.3)

            HStack(spacing: 20) {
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

                Toggle("Îlot flottant", isOn: $viewModel.showStatusIsland)
            }
            .toggleStyle(.switch)
            .font(.callout)

            if viewModel.wrapperInspection.exists && !viewModel.isWorking {
                HStack {
                    Button {
                        viewModel.startAutomatedSetup(forceRebuild: true)
                    } label: {
                        Label(
                            "Réinstaller un wrapper propre",
                            systemImage: "arrow.triangle.2.circlepath")
                    }
                    .adaptiveGlassButton()
                    Spacer()
                }
            }
        }
        .padding(18)
        .adaptiveGlassCard(cornerRadius: 22)
    }

    private var legalFooter: some View {
        Text(
            "Outil communautaire non officiel (GPL-3.0) · Sans affiliation avec HoYoverse / Cognosphere · Utilise Wine/DXMT/Sikarugir amont sans patch anti-cheat."
        )
        .font(.caption2)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 8)
    }
}

private struct StepRowView: View {
    let step: SetupStepState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                stepIcon
                    .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(step.id.title)
                        .font(.subheadline.weight(.semibold))
                    Text(detailText)
                        .font(.caption)
                        .foregroundStyle(detailColor)
                        .lineLimit(2)
                }

                Spacer()

                trailingBadge
            }

            if case .inProgress(let progress, _) = step.status {
                if let progress {
                    ProgressView(value: progress)
                        .tint(CosmicPalette.starlightTeal)
                        .progressViewStyle(.linear)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(CosmicPalette.starlightTeal)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.white.opacity(step.status.isInProgress ? 0.09 : 0.04))
        )
    }

    @ViewBuilder
    private var stepIcon: some View {
        switch step.status {
        case .pending:
            Image(systemName: step.id.systemImage)
                .foregroundStyle(.secondary)
        case .inProgress:
            ProgressView()
                .controlSize(.small)
        case .waitingForUser:
            Image(systemName: "hand.tap.fill")
                .foregroundStyle(CosmicPalette.planetAmber)
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(CosmicPalette.auroraMint)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(CosmicPalette.coralWarning)
        }
    }

    @ViewBuilder
    private var trailingBadge: some View {
        switch step.status {
        case .inProgress(let progress, _):
            if let progress {
                Text("\(Int((progress * 100).rounded())) %")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(CosmicPalette.starlightTeal)
            }
        case .completed:
            Text("OK")
                .font(.caption2.weight(.bold))
                .foregroundStyle(CosmicPalette.auroraMint)
        case .waitingForUser:
            Text("Action requise")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(CosmicPalette.planetAmber)
        case .failed:
            Text("Erreur")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(CosmicPalette.coralWarning)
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
            CosmicPalette.coralWarning
        case .waitingForUser:
            CosmicPalette.planetAmber
        default:
            .secondary
        }
    }
}

private struct LogsSheetView: View {
    @Bindable var viewModel: LauncherViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label("Logs en direct", systemImage: "terminal")
                    .font(.headline)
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
                .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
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

    private func color(for level: LogEntry.Level) -> Color {
        switch level {
        case .info:
            .primary
        case .command:
            CosmicPalette.starlightTeal
        case .warning:
            CosmicPalette.planetAmber
        case .error:
            CosmicPalette.coralWarning
        }
    }
}

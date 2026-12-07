import AppKit
import PetitMacCore
import SwiftUI

struct MainWindowView: View {
    @Bindable var viewModel: LauncherViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isProgressHovered = false

    var body: some View {
        ZStack {
            FullBleedArtworkBackdrop(
                backgroundURL: viewModel.assets?.backgroundURL,
                accentGlow: backdropAccentGlow
            )

            VStack(alignment: .leading, spacing: 0) {
                brandHeader
                    .padding(.top, 50)
                    .padding(.leading, 28)

                if let error = viewModel.errorBanner {
                    errorBanner(error)
                        .padding(.horizontal, 28)
                        .padding(.top, 14)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                } else if viewModel.systemStatus.isVirtualMachine {
                    vmWarningBanner
                        .padding(.horizontal, 28)
                        .padding(.top, 14)
                }

                Spacer(minLength: 16)

                bottomDock
                    .padding(.horizontal, 28)
                    .padding(.bottom, 22)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay(alignment: .topTrailing) {
                floatingHUDControls
                    .padding(.top, 12)
                    .padding(.trailing, 28)
            }
            .ignoresSafeArea(.container, edges: .top)
        }
        .preferredColorScheme(.dark)
        .frame(minWidth: 880, idealWidth: 1080, minHeight: 540, idealHeight: 640)
        .task {
            await viewModel.bootstrapOnAppear()
        }
        .sheet(item: $viewModel.activeSheet) { sheet in
            switch sheet {
            case .install:
                InstallGameSheet(viewModel: viewModel)
            case .runtime:
                RuntimeSetupSheet(viewModel: viewModel)
            case .settings:
                GameSettingsSheet(viewModel: viewModel)
            case .storage:
                StorageSheet(viewModel: viewModel)
            case .diagnostics:
                DiagnosticsSheet(viewModel: viewModel)
            }
        }
        .confirmationDialog(
            "Uninstall Petit Planet?",
            isPresented: $viewModel.isUninstallConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Uninstall Game Files", role: .destructive) {
                viewModel.uninstallGame()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Removes Petit Planet files from \(viewModel.abbreviatedInstallPath). Your Wine runtime and settings stay intact."
            )
        }
        .confirmationDialog(
            "Reset Petit Mac Completely?",
            isPresented: $viewModel.isResetAllConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Reset Everything", role: .destructive) {
                viewModel.resetEverything()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Deletes Petit Planet game files, the Wine 11 + DXMT runtime, the Windows prefix, and all caches."
            )
        }
        .animation(
            reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.88),
            value: viewModel.primaryAction
        )
        .animation(
            reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.88),
            value: viewModel.errorBanner
        )
    }

    private var backdropAccentGlow: Color {
        if viewModel.isGameRunning { return PetitStyle.meadowGreen }
        if viewModel.isBusy { return PetitStyle.starAmber }
        return PetitStyle.starseaBlue
    }

    // MARK: - Top Brand Header & Floating HUD Bar

    @ViewBuilder
    private var brandHeader: some View {
        if let themeURL = viewModel.assets?.themeURL {
            CachedLocalImage(
                url: themeURL,
                contentMode: .fit,
                trimTransparentPadding: true
            )
            .frame(maxWidth: 332, maxHeight: 144, alignment: .leading)
            .shadow(color: .black.opacity(0.55), radius: 16, y: 4)
            .allowsHitTesting(false)
        } else if let logoURL = viewModel.assets?.logoURL {
            CachedLocalImage(
                url: logoURL,
                contentMode: .fit,
                trimTransparentPadding: true
            )
            .frame(maxWidth: 210, maxHeight: 74, alignment: .leading)
            .shadow(color: .black.opacity(0.5), radius: 12, y: 4)
            .allowsHitTesting(false)
        } else {
            HStack(spacing: 12) {
                PetitPlanetEmblem(size: 40, isActive: viewModel.isGameRunning)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Petit Planet")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(PetitStyle.inkPrimary)
                    Text("Native macOS Launcher")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(PetitStyle.inkSecondary)
                }
            }
            .shadow(color: .black.opacity(0.45), radius: 10, y: 3)
            .allowsHitTesting(false)
        }
    }

    private var floatingHUDControls: some View {
        AdaptiveGlassContainer(spacing: 4) {
            HStack(spacing: 4) {
                statusPill

                Rectangle()
                    .fill(.white.opacity(0.18))
                    .frame(width: 1, height: 16)
                    .padding(.horizontal, 4)

                HUDIconButton(
                    symbol: "shippingbox",
                    help: "Runtime & Wine 11 + DXMT",
                    dotColor: viewModel.hasRuntimeAttention ? PetitStyle.starGold : nil
                ) {
                    viewModel.activeSheet = .runtime
                }

                HUDIconButton(
                    symbol: "internaldrive",
                    help: "Storage & Files"
                ) {
                    viewModel.activeSheet = .storage
                }

                HUDIconButton(
                    symbol: "stethoscope",
                    help: "Diagnostics & Activity Logs (⌘⇧L)",
                    dotColor: viewModel.hasLogErrors ? PetitStyle.coral : nil
                ) {
                    viewModel.activeSheet = .diagnostics
                }

                HUDIconButton(
                    symbol: "gearshape",
                    help: "Game Settings (⌘,)"
                ) {
                    viewModel.activeSheet = .settings
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .padding(.vertical, 4)
            .adaptiveGlassCapsule(
                tint: Color.black.opacity(0.36),
                borderColor: .white.opacity(0.18)
            )
        }
    }

    private var statusPill: some View {
        let status = viewModel.statusPresentation
        let color = status.tone.color

        return HStack(spacing: 7) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
                .shadow(color: color.opacity(0.75), radius: 4)
            Text(status.label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Status: \(status.label)")
    }

    // MARK: - Banners

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(PetitStyle.coral)

            Text(message)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(2)

            Spacer(minLength: 8)

            Button("Logs") {
                viewModel.activeSheet = .diagnostics
            }
            .adaptiveGlassButton()
            .controlSize(.mini)

            Button {
                viewModel.errorBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 22, height: 22)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityLabel("Dismiss error")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: 520, alignment: .leading)
        .adaptiveGlassCard(
            cornerRadius: 14,
            tint: PetitStyle.coral.opacity(0.24),
            borderColor: PetitStyle.coral.opacity(0.55)
        )
    }

    private var vmWarningBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "desktopcomputer.trianglebadge.exclamationmark")
                .foregroundStyle(PetitStyle.starAmber)
            Text(
                "Virtual machine detected — macOS VMs lack full Metal/DXMT support. Physical Apple Silicon Mac recommended."
            )
            .font(.caption)
            .foregroundStyle(.white.opacity(0.92))
            .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: 520, alignment: .leading)
        .adaptiveGlassCard(
            cornerRadius: 14,
            tint: PetitStyle.starAmber.opacity(0.20),
            borderColor: PetitStyle.starAmber.opacity(0.45)
        )
    }

    // MARK: - Bottom Left & Right Dock

    private var bottomDock: some View {
        HStack(alignment: .bottom, spacing: 24) {
            bottomLeftColumn
            Spacer(minLength: 16)
            bottomRightActionDock
        }
    }

    private var bottomLeftColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let highlights = viewModel.assets?.snapshot.highlights {
                HighlightsPillButton {
                    viewModel.openExternalURL(highlights.link)
                }
            }

            eventsPanel

            if !resolvedSocialLinks.isEmpty {
                HStack(spacing: 6) {
                    ForEach(resolvedSocialLinks) { item in
                        SocialPillButton(
                            label: item.label,
                            symbolName: item.symbolName
                        ) {
                            viewModel.openExternalURL(item.link)
                        }
                    }
                }
            }

            Text(
                "Unofficial community launcher — not affiliated with HoYoverse / Cognosphere · \(viewModel.appVersionLabel)"
            )
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.55))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        }
    }

    private var resolvedSocialLinks: [HoYoPlaySocialLink] {
        guard let links = viewModel.assets?.snapshot.socialLinks else { return [] }
        var seenLabels: Set<String> = []
        var result: [HoYoPlaySocialLink] = []
        for item in links {
            let presentation = HoYoPlaySocialLink.presentation(for: item.link)
            guard seenLabels.insert(presentation.label).inserted else { continue }
            result.append(
                HoYoPlaySocialLink(
                    id: item.id,
                    label: presentation.label,
                    symbolName: presentation.symbolName,
                    link: item.link
                )
            )
            if result.count == 5 {
                break
            }
        }
        return result
    }

    @ViewBuilder
    private var eventsPanel: some View {
        let posts = viewModel.assets?.snapshot.posts ?? []
        if !posts.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("Announcements & Events")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                    Spacer()
                    if viewModel.isRefreshingMetadata {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.68)
                    }
                }
                .padding(.bottom, 2)

                VStack(alignment: .leading, spacing: 2) {
                    ForEach(posts.prefix(3)) { post in
                        AnnouncementRowButton(post: post) {
                            if let url = post.link {
                                viewModel.openExternalURL(url)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(width: 392, alignment: .leading)
            .adaptiveGlassCard(
                cornerRadius: 16,
                tint: .black.opacity(0.40),
                borderColor: .white.opacity(0.14)
            )
        } else if let intro = viewModel.assets?.snapshot.introduction {
            Text(intro)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.84))
                .lineLimit(2)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: 392, alignment: .leading)
                .adaptiveGlassCard(
                    cornerRadius: 14,
                    tint: .black.opacity(0.38),
                    borderColor: .white.opacity(0.14)
                )
        }
    }

    // MARK: - Bottom Right Action Dock

    private var bottomRightActionDock: some View {
        VStack(alignment: .trailing, spacing: 9) {
            metadataCapsulesRow

            if let hint = actionHintText {
                Text(hint)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .adaptiveGlassCapsule(
                        tint: .black.opacity(0.44),
                        borderColor: .white.opacity(0.15)
                    )
                    .transition(.opacity)
            }

            HStack(spacing: 10) {
                overflowMenuButton
                primaryActionControl
            }
        }
    }

    @ViewBuilder
    private var metadataCapsulesRow: some View {
        HStack(spacing: 6) {
            if let version = viewModel.installedVersionBadge {
                infoCapsule(
                    text: version,
                    symbol: viewModel.hasGameUpdate ? "arrow.down.circle.fill" : nil,
                    accent: viewModel.hasGameUpdate ? PetitStyle.starGold : nil
                )
            } else if let remote = viewModel.remoteVersionTag {
                infoCapsule(text: "v\(remote)", symbol: nil, accent: nil)
            }

            if let playTime = viewModel.gameRecord.formattedPlayTime {
                infoCapsule(text: playTime, symbol: "clock", accent: nil)
            }

            if viewModel.runtimeInspection.isWineInstalled {
                infoCapsule(text: viewModel.runtimeSummaryText, symbol: "cpu", accent: nil)
            }
        }
    }

    private func infoCapsule(text: String, symbol: String?, accent: Color?) -> some View {
        HStack(spacing: 5) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent ?? .white.opacity(0.75))
            }
            Text(text)
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.90))
                .lineLimit(1)
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 4.5)
        .adaptiveGlassCapsule(
            tint: .black.opacity(0.38),
            borderColor: (accent ?? .white).opacity(0.18)
        )
    }

    private var actionHintText: String? {
        if viewModel.isBusy {
            let detail = viewModel.progressDetail
            if isProgressHovered, !detail.isEmpty {
                return detail
            }
            if viewModel.activeOperation == .installingGame
                || viewModel.activeOperation == .updatingGame
            {
                return detail.isEmpty
                    ? "Keep Petit Mac open — pause and resume any time"
                    : detail
            }
            return detail.isEmpty ? nil : detail
        }
        if viewModel.gameRecord.status == .paused {
            return "Download paused — already verified files will be skipped on resume"
        }
        if viewModel.isGameInstalled && viewModel.needsRuntimeSetup {
            return "Install Wine 11 + DXMT runtime to launch Petit Planet"
        }
        return nil
    }

    private var overflowMenuButton: some View {
        Menu {
            Button {
                viewModel.activeSheet = .settings
            } label: {
                Label("Game Settings…", systemImage: "gearshape")
            }

            Button {
                viewModel.activeSheet = .runtime
            } label: {
                Label("Runtime & Wine…", systemImage: "shippingbox")
            }

            Divider()

            if viewModel.isGameInstalled {
                Button {
                    viewModel.verifyAndRepairGame()
                } label: {
                    Label("Verify & Repair Files", systemImage: "checkmark.shield")
                }
                .disabled(viewModel.isBusy || viewModel.isGameRunning)

                Button {
                    viewModel.openInstallSheet()
                } label: {
                    Label("Voice Packs & Location…", systemImage: "waveform")
                }
                .disabled(viewModel.isBusy || viewModel.isGameRunning)
            } else {
                Button {
                    viewModel.chooseExistingInstallationFolder()
                } label: {
                    Label("Use Existing Installation…", systemImage: "folder.badge.plus")
                }
                .disabled(viewModel.isBusy)
            }

            Button {
                viewModel.revealGameFolderInFinder()
            } label: {
                Label("Reveal Game Folder in Finder", systemImage: "folder")
            }

            Button {
                Task { await viewModel.refreshMetadata(force: true) }
            } label: {
                Label("Refresh Updates & News", systemImage: "arrow.clockwise")
            }
            .disabled(viewModel.isRefreshingMetadata)

            if viewModel.isGameInstalled {
                Divider()
                Button(role: .destructive) {
                    viewModel.isUninstallConfirmationPresented = true
                } label: {
                    Label("Uninstall Petit Planet…", systemImage: "trash")
                }
                .disabled(viewModel.isBusy || viewModel.isGameRunning)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
                .frame(width: 50, height: 50)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(width: 50, height: 50)
        .contentShape(Circle())
        .adaptiveGlassCapsule(
            tint: .black.opacity(0.40),
            borderColor: .white.opacity(0.22)
        )
        .focusEffectDisabled()
        .help("Game Options")
        .accessibilityLabel("Game Options")
    }

    @ViewBuilder
    private var primaryActionControl: some View {
        switch viewModel.primaryAction {
        case .working:
            progressPillControl
        case .running:
            Button {
                viewModel.stopGame()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "stop.fill")
                        .font(.subheadline.weight(.bold))
                    Text("Stop Game")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .lineLimit(1)
                }
            }
            .buttonStyle(PrimaryCTAButtonStyle(variant: .destructive))
            .focusEffectDisabled()
            .help("Stop active Petit Planet session (⌘.)")
        default:
            Button {
                viewModel.handlePrimaryAction()
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: primaryButtonSymbol)
                        .font(.subheadline.weight(.bold))
                    Text(primaryButtonTitle)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .lineLimit(1)
                }
            }
            .buttonStyle(PrimaryCTAButtonStyle(variant: .gold))
            .focusEffectDisabled()
            .disabled(viewModel.primaryAction == .unsupportedMacOS)
            .opacity(viewModel.primaryAction == .unsupportedMacOS ? 0.5 : 1)
        }
    }

    private var progressPillControl: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(viewModel.progressHeadline)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.white.opacity(0.18))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [PetitStyle.starWarm, PetitStyle.starGold],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(
                                width: max(
                                    10,
                                    proxy.size.width * CGFloat(viewModel.currentProgressFraction)
                                )
                            )
                    }
                }
                .frame(height: 6)
            }
            .frame(width: 215)

            Button {
                viewModel.pauseOrCancelActiveOperation()
            } label: {
                Image(
                    systemName: viewModel.activeOperation == .installingGame
                        || viewModel.activeOperation == .updatingGame
                        ? "pause.fill" : "xmark"
                )
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(.white.opacity(0.16), in: Circle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help("Pause / Cancel")
            .accessibilityLabel("Pause or cancel operation")
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .frame(height: 50)
        .adaptiveGlassCapsule(
            tint: .black.opacity(0.46),
            borderColor: PetitStyle.starGold.opacity(0.38)
        )
        .onHover { hovered in
            isProgressHovered = hovered
        }
    }

    private var primaryButtonTitle: String {
        switch viewModel.primaryAction {
        case .unsupportedMacOS:
            "macOS 14.6+ Required"
        case .installRosetta:
            "Install Rosetta 2"
        case .installGame:
            "Install Petit Planet"
        case .resumeDownload:
            "Resume Download"
        case .setupRuntime:
            "Set Up Runtime"
        case .updateGame(let version):
            "Update to \(version)"
        case .play:
            "Play"
        case .running:
            "Stop Game"
        case .working:
            "Working…"
        }
    }

    private var primaryButtonSymbol: String {
        switch viewModel.primaryAction {
        case .unsupportedMacOS:
            "exclamationmark.triangle.fill"
        case .installRosetta, .installGame, .updateGame:
            "arrow.down.circle.fill"
        case .resumeDownload, .play:
            "play.fill"
        case .setupRuntime:
            "shippingbox.fill"
        case .running:
            "stop.fill"
        case .working:
            "hourglass"
        }
    }
}

// MARK: - Interactive HUD Controls

private struct HUDIconButton: View {
    let symbol: String
    let help: String
    var dotColor: Color? = nil
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: symbol)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.white.opacity(isHovered ? 1.0 : 0.88))
                    .frame(width: 30, height: 30)
                    .background(
                        Circle()
                            .fill(.white.opacity(isHovered ? 0.16 : 0))
                    )
                    .contentShape(Circle())

                if let dotColor {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6, height: 6)
                        .shadow(color: .black.opacity(0.6), radius: 2)
                        .offset(x: -4, y: 4)
                }
            }
            .scaleEffect(isHovered && !reduceMotion ? 1.04 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
        }
        .buttonStyle(.plain)
        .clipShape(Circle())
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct HighlightsPillButton: View {
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(PetitStyle.starGold)

                Text("Version Highlights")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.96))
                    .lineLimit(1)

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(isHovered ? 0.95 : 0.65))
                    .offset(
                        x: isHovered && !reduceMotion ? 1.5 : 0,
                        y: isHovered && !reduceMotion ? -1.5 : 0
                    )
            }
            .fixedSize()
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .adaptiveGlassCapsule(
                tint: isHovered ? .white.opacity(0.14) : .black.opacity(0.38),
                borderColor: .white.opacity(isHovered ? 0.32 : 0.20)
            )
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .help("Open Petit Planet Official Highlights")
    }
}

private struct AnnouncementRowButton: View {
    let post: HoYoPlayPost
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    private var badgeColor: Color {
        switch post.category {
        case "Event":
            PetitStyle.starseaBlue
        case "Info":
            PetitStyle.meadowGreen
        default:
            PetitStyle.starGold
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(post.category)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(
                        badgeColor == PetitStyle.starGold ? PetitStyle.starWarm : badgeColor
                    )
                    .frame(minWidth: 44)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(badgeColor.opacity(0.18), in: Capsule())

                Text(post.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(isHovered ? 1.0 : 0.90))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 6)

                Text(post.date)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.55))

                if post.link != nil {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(isHovered ? 0.85 : 0.28))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.white.opacity(isHovered && post.link != nil ? 0.10 : 0))
            )
            .padding(.horizontal, -8)
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .disabled(post.link == nil)
        .onHover { isHovered = $0 }
    }
}

private struct SocialPillButton: View {
    let label: String
    let symbolName: String
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbolName)
                    .font(.system(size: 11, weight: .medium))
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .fixedSize()
            .foregroundStyle(.white.opacity(isHovered ? 1.0 : 0.84))
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .adaptiveGlassCapsule(
                tint: isHovered ? .white.opacity(0.14) : .black.opacity(0.36),
                borderColor: .white.opacity(isHovered ? 0.28 : 0.15)
            )
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
    }
}

private struct PrimaryCTAButtonStyle: ButtonStyle {
    enum Variant {
        case gold
        case destructive
    }

    let variant: Variant
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(variant == .gold ? PetitStyle.ctaInk : .white)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 24)
            .frame(minWidth: 220, minHeight: 50, maxHeight: 50)
            .background {
                switch variant {
                case .gold:
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [PetitStyle.starWarm, PetitStyle.starGold],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                case .destructive:
                    Capsule()
                        .fill(PetitStyle.coral.gradient)
                }
            }
            .overlay {
                Capsule()
                    .fill(.white.opacity(isHovered ? 0.14 : 0))
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        .white.opacity(variant == .gold ? 0.50 : 0.28),
                        lineWidth: 1
                    )
            }
            .shadow(
                color: (variant == .gold ? PetitStyle.starGold : PetitStyle.coral)
                    .opacity(isHovered ? 0.48 : 0.34),
                radius: isHovered ? 20 : 14,
                y: isHovered ? 6 : 4
            )
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.10), value: configuration.isPressed
            )
            .onHover { isHovered = $0 }
    }
}

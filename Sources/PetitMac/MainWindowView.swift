import AppKit
import PetitMacCore
import SwiftUI
import UniformTypeIdentifiers

struct MainWindowView: View {
    @Bindable var viewModel: LauncherViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            LauncherBackdrop(accentGlow: backdropAccentGlow)

            VStack(spacing: 12) {
                headerRow

                if let error = viewModel.errorBanner {
                    errorBannerView(error)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                stageContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if viewModel.launcherMode == .welcome || viewModel.launcherMode == .setup {
                    setupActionBar
                }

                footerNotice
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 14)
        }
        .preferredColorScheme(.dark)
        .frame(minWidth: 540, idealWidth: 580, minHeight: 540, idealHeight: 580)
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
        .confirmationDialog(
            "Reset Petit Mac Installation?",
            isPresented: $viewModel.isResetConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Reset Installation", role: .destructive) {
                viewModel.resetManagedInstallation()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "This removes PetitPlanet.app, cached downloads, and any HoYoPlay or game files stored inside it. You will need to run setup again."
            )
        }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
            viewModel.recheckDownloadsFolder()
        }
        .animation(
            reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.86),
            value: viewModel.launcherMode
        )
        .animation(
            reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.86),
            value: viewModel.errorBanner
        )
        .animation(
            reduceMotion ? nil : .easeOut(duration: 0.25),
            value: viewModel.overallProgress
        )
    }

    private var backdropAccentGlow: Color {
        switch viewModel.launcherMode {
        case .running:
            PetitStyle.meadowGreen
        case .ready:
            PetitStyle.starseaBlue
        case .setup:
            PetitStyle.starAmber
        case .welcome:
            PetitStyle.starseaBlue
        }
    }

    @ViewBuilder
    private var stageContent: some View {
        switch viewModel.launcherMode {
        case .welcome:
            WelcomeSetupView(viewModel: viewModel)
        case .setup:
            SetupProgressView(viewModel: viewModel)
        case .ready, .running:
            ReadyPlayView(viewModel: viewModel)
        }
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            HStack(spacing: 9) {
                PetitPlanetEmblem(size: 24, isActive: viewModel.isGameRunning)

                Text("Petit Mac")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.inkPrimary)

                statusBadge
            }

            Spacer()

            AdaptiveGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        viewModel.isLogsSheetPresented = true
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "terminal")
                                .foregroundStyle(PetitStyle.inkPrimary)
                            if viewModel.hasLogErrors {
                                Circle()
                                    .fill(PetitStyle.coral)
                                    .frame(width: 6, height: 6)
                                    .offset(x: 3, y: -3)
                            }
                        }
                    }
                    .adaptiveGlassButton()
                    .help("Activity Logs (⌘⇧L)")
                    .accessibilityLabel("Show Activity Logs")

                    Button {
                        viewModel.isSettingsPopoverPresented.toggle()
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .foregroundStyle(PetitStyle.inkPrimary)
                    }
                    .adaptiveGlassButton()
                    .help("Options (⌘,)")
                    .accessibilityLabel("Open Options")
                    .popover(
                        isPresented: $viewModel.isSettingsPopoverPresented,
                        arrowEdge: .bottom
                    ) {
                        SettingsPopoverView(viewModel: viewModel)
                    }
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
            } else if !viewModel.systemStatus.isMacOSSupported {
                PetitStyle.coral
            } else if viewModel.needsRosettaInstall {
                PetitStyle.starAmber
            } else {
                PetitStyle.starseaBlue
            }

        let label =
            if viewModel.isGameRunning {
                "Playing"
            } else if viewModel.isUpdatingEngine {
                "Updating"
            } else if viewModel.isWorking {
                "Setting Up"
            } else if viewModel.isReadyToPlay {
                "Ready"
            } else if !viewModel.systemStatus.isMacOSSupported {
                "Unsupported"
            } else if viewModel.needsRosettaInstall {
                "Needs Rosetta"
            } else {
                "Setup"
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
        .adaptiveGlassCapsule(tint: color.opacity(0.20), borderColor: color.opacity(0.42))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Status: \(label)")
    }

    private func errorBannerView(_ message: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(PetitStyle.coral)

            Text(message)
                .font(.caption)
                .foregroundStyle(PetitStyle.inkPrimary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button("Logs") {
                viewModel.isLogsSheetPresented = true
            }
            .adaptiveGlassButton()
            .controlSize(.mini)

            Button {
                viewModel.errorBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(PetitStyle.inkSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss error")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .adaptiveGlassCard(
            cornerRadius: 14,
            tint: PetitStyle.coral.opacity(0.20),
            borderColor: PetitStyle.coral.opacity(0.50)
        )
    }

    private var setupActionBar: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(viewModel.headlineStatus)
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(PetitStyle.inkPrimary)
                        .lineLimit(1)

                    if viewModel.launcherMode == .setup {
                        Text(viewModel.overallPercentText)
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(PetitStyle.starGold)
                    }
                }

                if viewModel.launcherMode == .setup {
                    ProgressView(value: viewModel.overallProgress)
                        .tint(PetitStyle.starGold)
                        .progressViewStyle(.linear)
                } else {
                    Text(welcomeActionSubtitle)
                        .font(.caption)
                        .foregroundStyle(PetitStyle.inkSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            AdaptiveGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if viewModel.isBusy {
                        Button("Cancel", role: .destructive) {
                            viewModel.cancelCurrentTask()
                        }
                        .adaptiveGlassButton()
                    }

                    setupPrimaryButton
                }
            }
            .layoutPriority(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .adaptiveGlassCard(cornerRadius: 18, tint: PetitStyle.surface.opacity(0.42))
    }

    private var welcomeActionSubtitle: String {
        if !viewModel.systemStatus.isMacOSSupported {
            return "Update macOS to 14.6 or later to continue"
        }
        if viewModel.needsRosettaInstall {
            return "Required once on Apple Silicon Macs"
        }
        return "Automatic download and setup — a few minutes"
    }

    @ViewBuilder
    private var setupPrimaryButton: some View {
        if viewModel.needsRosettaInstall && !viewModel.isBusy {
            Button {
                viewModel.installRosetta()
            } label: {
                Label("Install Rosetta 2", systemImage: "arrow.down.circle.fill")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.ctaInk)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
            }
            .adaptiveGlassProminentButton()
            .tint(PetitStyle.starGold)
            .disabled(!viewModel.systemStatus.isMacOSSupported)
        } else if viewModel.shouldShowHoYoPlayCard, let installer = viewModel.detectedInstallerURL {
            Button {
                viewModel.runHoYoPlayInstaller(installerURL: installer)
            } label: {
                Label("Install HoYoPlay", systemImage: "arrow.down.app.fill")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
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
                    setupButtonTitle,
                    systemImage: viewModel.isWorking ? "hourglass" : "arrow.down.circle.fill"
                )
                .font(.system(.subheadline, design: .rounded, weight: .bold))
                .foregroundStyle(PetitStyle.ctaInk)
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
            .adaptiveGlassProminentButton()
            .tint(PetitStyle.starGold)
            .disabled(viewModel.isBusy || !viewModel.systemStatus.isMacOSSupported)
        }
    }

    private var setupButtonTitle: String {
        if viewModel.isWorking {
            return "Setting Up…"
        }
        if viewModel.hasStartedSetup {
            return "Continue Setup"
        }
        return "Set Up Petit Planet"
    }

    private var footerNotice: some View {
        Text(
            "Unofficial community tool — not affiliated with HoYoverse / Cognosphere · GPL-3.0"
        )
        .font(.caption2)
        .foregroundStyle(PetitStyle.inkMuted)
        .multilineTextAlignment(.center)
    }
}

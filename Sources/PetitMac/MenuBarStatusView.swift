import SwiftUI

struct MenuBarStatusView: View {
    @Bindable var viewModel: LauncherViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                PetitPlanetEmblem(size: 24, isActive: viewModel.isGameRunning)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Petit Mac")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(PetitStyle.inkPrimary)
                    Text(viewModel.headlineStatus)
                        .font(.caption)
                        .foregroundStyle(PetitStyle.inkSecondary)
                        .lineLimit(1)
                }

                Spacer()

                if viewModel.isBusy {
                    Text(viewModel.overallPercentText)
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(PetitStyle.starGold)
                } else {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 8, height: 8)
                }
            }

            if viewModel.isBusy {
                ProgressView(value: viewModel.overallProgress)
                    .tint(PetitStyle.starGold)
            }

            Divider()
                .overlay(PetitStyle.border.opacity(0.45))

            HStack(spacing: 8) {
                if viewModel.isGameRunning {
                    Button {
                        viewModel.stopGame()
                    } label: {
                        Label("Stop Game", systemImage: "stop.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .adaptiveGlassProminentButton()
                    .tint(PetitStyle.coral)
                } else if viewModel.isReadyToPlay {
                    Button {
                        viewModel.launchGame()
                    } label: {
                        Label("Launch", systemImage: "play.fill")
                            .foregroundStyle(PetitStyle.ctaInk)
                            .frame(maxWidth: .infinity)
                    }
                    .adaptiveGlassProminentButton()
                    .tint(PetitStyle.starGold)
                    .disabled(viewModel.isBusy)
                } else {
                    Button {
                        viewModel.bringMainWindowToFront()
                        if !viewModel.needsRosettaInstall && viewModel.systemStatus.isMacOSSupported
                        {
                            viewModel.startAutomatedSetup()
                        }
                    } label: {
                        Label(
                            viewModel.needsRosettaInstall ? "Open Setup" : "Set Up",
                            systemImage: "arrow.down.circle.fill"
                        )
                        .foregroundStyle(PetitStyle.ctaInk)
                        .frame(maxWidth: .infinity)
                    }
                    .adaptiveGlassProminentButton()
                    .tint(PetitStyle.starGold)
                    .disabled(viewModel.isBusy)
                }

                Button {
                    viewModel.bringMainWindowToFront()
                } label: {
                    Image(systemName: "macwindow")
                }
                .adaptiveGlassButton()
                .help("Open Petit Mac Window")
                .accessibilityLabel("Open Petit Mac Window")
            }

            if viewModel.wrapperInspection.exists {
                Toggle(
                    "FPS Overlay (Metal HUD)",
                    isOn: Binding(
                        get: { viewModel.enableMetalHUD },
                        set: { viewModel.updateMetalHUD($0) }
                    )
                )
                .font(.caption)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .tint(PetitStyle.starGold)
                .disabled(viewModel.isBusy)
            }

            Divider()
                .overlay(PetitStyle.border.opacity(0.45))

            HStack {
                Button {
                    viewModel.bringMainWindowToFront()
                    viewModel.isLogsSheetPresented = true
                } label: {
                    Label("Activity Logs", systemImage: "terminal")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(PetitStyle.inkSecondary)

                Spacer()

                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(PetitStyle.inkSecondary)
            }
        }
        .padding(14)
        .frame(width: 276)
        .background(PetitStyle.canvas)
        .preferredColorScheme(.dark)
    }

    private var statusDotColor: Color {
        if viewModel.isGameRunning || viewModel.isReadyToPlay {
            return PetitStyle.meadowGreen
        }
        if !viewModel.systemStatus.isMacOSSupported {
            return PetitStyle.coral
        }
        if viewModel.needsRosettaInstall {
            return PetitStyle.starAmber
        }
        return PetitStyle.starseaBlue
    }
}

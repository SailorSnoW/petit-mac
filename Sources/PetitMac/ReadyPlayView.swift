import PetitMacCore
import SwiftUI

struct ReadyPlayView: View {
    @Bindable var viewModel: LauncherViewModel

    var body: some View {
        VStack(spacing: 12) {
            playHeroCard

            if viewModel.isUpdatingEngine || viewModel.needsEngineUpgrade {
                engineUpdateCard
            }

            quickControlsCard
        }
    }

    private var playHeroCard: some View {
        VStack(spacing: 16) {
            PetitPlanetEmblem(size: 64, isActive: viewModel.isGameRunning)
                .padding(.top, 6)

            VStack(spacing: 5) {
                Text("Petit Planet")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(PetitStyle.inkPrimary)

                Text(
                    viewModel.isGameRunning
                        ? "Running on your Mac — close the game normally or stop the session below."
                        : "Ready to launch via the official HoYoPlay client."
                )
                .font(.callout)
                .foregroundStyle(PetitStyle.inkSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 380)
            }

            heroPrimaryButton
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 22)
        .adaptiveGlassCard(
            cornerRadius: 22,
            tint: viewModel.isGameRunning
                ? PetitStyle.meadowGreen.opacity(0.10) : PetitStyle.surface.opacity(0.40),
            borderColor: viewModel.isGameRunning
                ? PetitStyle.meadowGreen.opacity(0.45) : PetitStyle.border.opacity(0.6)
        )
    }

    @ViewBuilder
    private var heroPrimaryButton: some View {
        if viewModel.isGameRunning {
            Button {
                viewModel.stopGame()
            } label: {
                Label("Stop Game", systemImage: "stop.fill")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 6)
            }
            .adaptiveGlassProminentButton()
            .tint(PetitStyle.coral)
            .controlSize(.large)
            .help("Force-close the active game session")
        } else {
            Button {
                viewModel.launchGame()
            } label: {
                Label("Launch Petit Planet", systemImage: "play.fill")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.ctaInk)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 6)
            }
            .adaptiveGlassProminentButton()
            .tint(PetitStyle.starGold)
            .controlSize(.large)
            .disabled(viewModel.isBusy)
            .help("Launch Petit Planet (⌘↩)")
        }
    }

    private var engineUpdateCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if viewModel.isUpdatingEngine {
                HStack {
                    Label(
                        viewModel.updateStatusText ?? "Updating engine…",
                        systemImage: "arrow.triangle.2.circlepath"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(PetitStyle.inkPrimary)
                    .lineLimit(1)

                    Spacer()

                    Text(viewModel.overallPercentText)
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(PetitStyle.starGold)

                    Button("Cancel", role: .destructive) {
                        viewModel.cancelCurrentTask()
                    }
                    .adaptiveGlassButton()
                    .controlSize(.mini)
                }

                ProgressView(value: viewModel.updateProgress)
                    .tint(PetitStyle.starGold)
                    .progressViewStyle(.linear)
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .font(.title3)
                        .foregroundStyle(PetitStyle.starGold)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Engine update available")
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .foregroundStyle(PetitStyle.inkPrimary)
                        Text(
                            "Wine \(viewModel.pinnedEngineArtifact.version) · your game files and progress stay untouched"
                        )
                        .font(.caption)
                        .foregroundStyle(PetitStyle.inkSecondary)
                    }

                    Spacer()

                    Button("Update") {
                        viewModel.installPinnedEngineUpgrade()
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .disabled(viewModel.isGameRunning)
                }
            }
        }
        .padding(14)
        .adaptiveGlassCard(
            cornerRadius: 16,
            tint: PetitStyle.starGold.opacity(0.12),
            borderColor: PetitStyle.starGold.opacity(0.42)
        )
    }

    private var quickControlsCard: some View {
        HStack(spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: "speedometer")
                    .font(.subheadline)
                    .foregroundStyle(
                        viewModel.enableMetalHUD ? PetitStyle.starGold : PetitStyle.inkSecondary
                    )

                VStack(alignment: .leading, spacing: 1) {
                    Text("FPS Overlay")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PetitStyle.inkPrimary)
                    Text("Metal Performance HUD")
                        .font(.caption2)
                        .foregroundStyle(PetitStyle.inkMuted)
                }

                Toggle(
                    "Metal Performance HUD",
                    isOn: Binding(
                        get: { viewModel.enableMetalHUD },
                        set: { viewModel.updateMetalHUD($0) }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(PetitStyle.starGold)
                .disabled(viewModel.isBusy || viewModel.isGameRunning)
                .help(
                    viewModel.isGameRunning
                        ? "Close the game to change performance options."
                        : "Show live frame rate and GPU stats while playing."
                )
            }

            Spacer(minLength: 8)

            Divider()
                .frame(height: 24)
                .overlay(PetitStyle.border.opacity(0.5))

            HStack(spacing: 8) {
                Text(viewModel.runtimeSummaryText)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(PetitStyle.inkSecondary)

                Button {
                    viewModel.revealWrapperInFinder()
                } label: {
                    Image(systemName: "folder")
                        .font(.caption)
                        .foregroundStyle(PetitStyle.inkPrimary)
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .help("Reveal in Finder (⌘⇧F)")
                .accessibilityLabel("Reveal installation in Finder")
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 11)
        .adaptiveGlassCard(cornerRadius: 16, tint: PetitStyle.surface.opacity(0.30))
    }
}

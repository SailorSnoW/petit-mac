import PetitMacCore
import SwiftUI

struct StatusIslandView: View {
    @Bindable var viewModel: LauncherViewModel
    let hasNotch: Bool
    let onExpansionChange: (Bool) -> Void

    @State private var isExpanded = false
    @Namespace private var islandNamespace

    var body: some View {
        AdaptiveGlassContainer(spacing: 12) {
            VStack(spacing: 0) {
                if isExpanded {
                    expandedIsland
                        .adaptiveGlassEffectID("island", in: islandNamespace)
                } else {
                    compactPill
                        .adaptiveGlassEffectID("island", in: islandNamespace)
                }
            }
            .padding(.top, hasNotch ? 6 : 4)
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .preferredColorScheme(.dark)
        .onHover { hovering in
            setExpanded(hovering)
        }
        .onTapGesture {
            setExpanded(!isExpanded)
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.78), value: isExpanded)
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: viewModel.overallProgress)
    }

    private var accentColor: Color {
        if viewModel.isGameRunning {
            return CosmicPalette.auroraMint
        }
        if viewModel.errorBanner != nil {
            return CosmicPalette.coralWarning
        }
        if viewModel.isWorking {
            return CosmicPalette.starlightTeal
        }
        if viewModel.isReadyToPlay {
            return CosmicPalette.starlightTeal
        }
        return CosmicPalette.planetAmber
    }

    private var compactPill: some View {
        HStack(spacing: 10) {
            compactLeadingIndicator

            Text(viewModel.headlineStatus)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)

            Spacer(minLength: 4)

            if viewModel.isGameRunning {
                Text("LIVE")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(CosmicPalette.auroraMint)
            } else {
                Text(viewModel.overallPercentText)
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .foregroundStyle(accentColor)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(width: 244, height: 36)
        .background(
            Capsule().fill(Color.black.opacity(hasNotch ? 0.65 : 0.42))
        )
        .adaptiveGlassCapsule(tint: accentColor.opacity(0.22), interactive: true)
    }

    @ViewBuilder
    private var compactLeadingIndicator: some View {
        if viewModel.isWorking {
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.2), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: max(viewModel.overallProgress, 0.08))
                    .stroke(accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 16, height: 16)
        } else if viewModel.isGameRunning {
            Circle()
                .fill(CosmicPalette.auroraMint)
                .frame(width: 9, height: 9)
                .shadow(color: CosmicPalette.auroraMint.opacity(0.9), radius: 5)
        } else {
            Image(systemName: viewModel.isReadyToPlay ? "sparkles" : "wand.and.stars")
                .font(.caption.weight(.semibold))
                .foregroundStyle(accentColor)
        }
    }

    private var expandedIsland: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(accentColor.opacity(0.24))
                        .frame(width: 32, height: 32)
                    Image(systemName: viewModel.menuBarSymbolName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(accentColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.headlineStatus)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(viewModel.subheadlineStatus)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.74))
                        .lineLimit(1)
                }

                Spacer()

                Text(viewModel.overallPercentText)
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(accentColor)
            }

            ProgressView(value: viewModel.overallProgress)
                .tint(accentColor)
                .progressViewStyle(.linear)

            HStack(spacing: 8) {
                if viewModel.isGameRunning {
                    Button {
                        viewModel.stopGame()
                    } label: {
                        Label("Arrêter", systemImage: "stop.fill")
                    }
                    .adaptiveGlassProminentButton()
                    .tint(CosmicPalette.coralWarning)
                    .controlSize(.small)
                } else if viewModel.isReadyToPlay {
                    Button {
                        viewModel.launchGame()
                    } label: {
                        Label("Jouer", systemImage: "play.fill")
                    }
                    .adaptiveGlassProminentButton()
                    .tint(CosmicPalette.starlightTeal)
                    .controlSize(.small)
                } else if viewModel.isWorking {
                    Button("Annuler", role: .destructive) {
                        viewModel.cancelCurrentTask()
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                } else {
                    Button {
                        viewModel.startAutomatedSetup()
                    } label: {
                        Label("Installer", systemImage: "wand.and.stars")
                    }
                    .adaptiveGlassProminentButton()
                    .tint(CosmicPalette.starlightTeal)
                    .controlSize(.small)
                }

                Button {
                    viewModel.bringMainWindowToFront()
                } label: {
                    Label("Fenêtre", systemImage: "macwindow")
                }
                .adaptiveGlassButton()
                .controlSize(.small)

                Spacer()

                Button {
                    viewModel.showStatusIsland = false
                } label: {
                    Image(systemName: "xmark")
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .help("Masquer l'îlot")
            }
        }
        .padding(14)
        .frame(width: 348)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color.black.opacity(0.68))
        )
        .adaptiveGlassCard(cornerRadius: 26, tint: accentColor.opacity(0.22), interactive: true)
    }

    private func setExpanded(_ expanded: Bool) {
        guard isExpanded != expanded else { return }
        isExpanded = expanded
        onExpansionChange(expanded)
    }
}

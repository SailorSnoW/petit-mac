import SwiftUI

struct MenuBarStatusView: View {
    @Bindable var viewModel: LauncherViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: viewModel.menuBarSymbolName)
                    .font(.title3)
                    .foregroundStyle(CosmicPalette.starlightTeal)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Petit Mac")
                        .font(.headline)
                    Text(viewModel.headlineStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(viewModel.overallPercentText)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(CosmicPalette.starlightTeal)
            }

            if viewModel.isWorking || !viewModel.isReadyToPlay {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: viewModel.overallProgress)
                        .tint(CosmicPalette.starlightTeal)
                    Text(viewModel.subheadlineStatus)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Divider()

            HStack(spacing: 8) {
                if viewModel.isGameRunning {
                    Button {
                        viewModel.stopGame()
                    } label: {
                        Label("Arrêter", systemImage: "stop.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .adaptiveGlassProminentButton()
                    .tint(CosmicPalette.coralWarning)
                } else if viewModel.isReadyToPlay {
                    Button {
                        viewModel.launchGame()
                    } label: {
                        Label("Jouer", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .adaptiveGlassProminentButton()
                    .tint(CosmicPalette.starlightTeal)
                } else {
                    Button {
                        viewModel.startAutomatedSetup()
                    } label: {
                        Label("Installer", systemImage: "wand.and.stars")
                            .frame(maxWidth: .infinity)
                    }
                    .adaptiveGlassProminentButton()
                    .disabled(viewModel.isWorking)
                }

                Button {
                    viewModel.bringMainWindowToFront()
                } label: {
                    Image(systemName: "macwindow")
                }
                .adaptiveGlassButton()
                .help("Ouvrir Petit Mac")
            }

            Toggle("Îlot flottant (Dynamic Island)", isOn: $viewModel.showStatusIsland)
                .toggleStyle(.switch)
                .font(.caption)

            Divider()

            Button("Quitter Petit Mac") {
                NSApp.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 280)
    }
}

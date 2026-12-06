import SwiftUI

struct MenuBarStatusView: View {
    @Bindable var viewModel: LauncherViewModel

    var body: some View {
        let palette = viewModel.theme.palette

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: viewModel.menuBarSymbolName)
                    .font(.title3)
                    .foregroundStyle(palette.starGold)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Petit Mac")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                    Text(viewModel.headlineStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(viewModel.overallPercentText)
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(palette.starAmber)
            }

            if viewModel.isWorking || !viewModel.isReadyToPlay {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: viewModel.overallProgress)
                        .tint(palette.starGold)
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
                    .tint(palette.coral)
                } else if viewModel.isReadyToPlay {
                    Button {
                        viewModel.launchGame()
                    } label: {
                        Label("Jouer", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .adaptiveGlassProminentButton()
                    .tint(palette.starGold)
                } else {
                    Button {
                        viewModel.startAutomatedSetup()
                    } label: {
                        Label("Installer", systemImage: "sparkles")
                            .frame(maxWidth: .infinity)
                    }
                    .adaptiveGlassProminentButton()
                    .tint(palette.starGold)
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
        .preferredColorScheme(viewModel.theme.colorScheme)
    }
}

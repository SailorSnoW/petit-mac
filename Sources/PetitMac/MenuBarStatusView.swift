import SwiftUI

struct MenuBarStatusView: View {
    @Bindable var viewModel: LauncherViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: viewModel.menuBarSymbolName)
                    .foregroundStyle(PetitStyle.starGold)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Petit Mac")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                    Text(viewModel.headlineStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if viewModel.isBusy || !viewModel.isReadyToPlay {
                    Text(viewModel.overallPercentText)
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(PetitStyle.starGold)
                }
            }

            if viewModel.isBusy {
                ProgressView(value: viewModel.overallProgress)
                    .tint(PetitStyle.starGold)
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
                    .tint(PetitStyle.coral)
                } else if viewModel.isReadyToPlay {
                    Button {
                        viewModel.launchGame()
                    } label: {
                        Label("Lancer", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .adaptiveGlassProminentButton()
                    .tint(PetitStyle.starGold)
                    .disabled(viewModel.isBusy)
                } else {
                    Button {
                        viewModel.startAutomatedSetup()
                    } label: {
                        Label("Installer", systemImage: "arrow.down.circle.fill")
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
                .help("Ouvrir la fenêtre")
            }

            Divider()

            Button("Quitter") {
                NSApp.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 260)
        .preferredColorScheme(.dark)
    }
}

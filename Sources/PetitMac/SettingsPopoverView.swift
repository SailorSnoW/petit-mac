import PetitMacCore
import SwiftUI

struct SettingsPopoverView: View {
    @Bindable var viewModel: LauncherViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Options")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.inkPrimary)
                Spacer()
                if viewModel.wrapperInspection.exists {
                    Text(viewModel.shortWineVersionLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(PetitStyle.inkSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(PetitStyle.surfaceTint.opacity(0.6), in: Capsule())
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                sectionHeader("Performance")

                settingToggleRow(
                    title: "FPS Overlay (Metal HUD)",
                    subtitle: "Show live frame rate and GPU stats while playing.",
                    isOn: Binding(
                        get: { viewModel.enableMetalHUD },
                        set: { viewModel.updateMetalHUD($0) }
                    )
                )

                Divider()
                    .overlay(PetitStyle.border.opacity(0.4))

                settingToggleRow(
                    title: "MSync Synchronization",
                    subtitle: "Recommended for smoother frame pacing on Apple Silicon.",
                    isOn: Binding(
                        get: { viewModel.enableMSync },
                        set: { viewModel.updateMSync($0) }
                    )
                )

                if viewModel.isGameRunning {
                    Text("Close the game to change performance options.")
                        .font(.caption2)
                        .foregroundStyle(PetitStyle.inkMuted)
                }
            }
            .padding(11)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(PetitStyle.surfaceWell.opacity(0.75))
            )

            VStack(alignment: .leading, spacing: 8) {
                sectionHeader("Installation")

                Text(viewModel.abbreviatedWrapperPath)
                    .font(.caption2.monospaced())
                    .foregroundStyle(PetitStyle.inkSecondary)
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(PetitStyle.surfaceWell.opacity(0.85))
                    )

                HStack(spacing: 8) {
                    Button {
                        viewModel.revealWrapperInFinder()
                    } label: {
                        Label("Reveal in Finder", systemImage: "folder")
                            .frame(maxWidth: .infinity)
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)

                    Button {
                        viewModel.refreshState()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .disabled(viewModel.isBusy)
                }
            }

            Divider()
                .overlay(PetitStyle.border.opacity(0.45))

            VStack(alignment: .leading, spacing: 6) {
                Button(role: .destructive) {
                    viewModel.isSettingsPopoverPresented = false
                    viewModel.isResetConfirmationPresented = true
                } label: {
                    Label("Reset Installation…", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .disabled(viewModel.isBusy || viewModel.isGameRunning)

                Text("Deletes the managed wrapper and cached downloads after confirmation.")
                    .font(.caption2)
                    .foregroundStyle(PetitStyle.inkMuted)
            }
        }
        .padding(16)
        .frame(width: 310)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(PetitStyle.inkMuted)
    }

    private func settingToggleRow(
        title: String,
        subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PetitStyle.inkPrimary)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(PetitStyle.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(PetitStyle.starGold)
                .disabled(
                    !viewModel.wrapperInspection.exists || viewModel.isBusy
                        || viewModel.isGameRunning
                )
        }
    }
}

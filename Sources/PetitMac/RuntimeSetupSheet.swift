import PetitMacCore
import SwiftUI

struct RuntimeSetupSheet: View {
    @Bindable var viewModel: LauncherViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Runtime & Compatibility")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.inkPrimary)
                Text(
                    "Petit Planet is a Windows game. Petit Mac manages these open-source components automatically with SHA-256 verification."
                )
                .font(.caption)
                .foregroundStyle(PetitStyle.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 0) {
                componentRow(
                    title: "Rosetta 2",
                    subtitle: viewModel.systemStatus.isAppleSilicon
                        ? "Apple Silicon x86_64 translation layer"
                        : "Not required on Intel Macs",
                    status: viewModel.needsRosettaInstall ? .missing : .ready,
                    sizeText: nil
                )

                Divider().overlay(PetitStyle.border.opacity(0.35))

                componentRow(
                    title: "Wine 11 Engine",
                    subtitle:
                        "\(viewModel.pinnedEngineArtifact.name) · LGPL-2.1 · Direct Wine 11 runtime",
                    status: viewModel.runtimeInspection.isWineInstalled
                        ? (viewModel.needsEngineUpgrade ? .updateAvailable : .ready)
                        : .missing,
                    sizeText: ByteCountFormatter.string(
                        fromByteCount: viewModel.pinnedEngineArtifact.expectedByteCount,
                        countStyle: .file
                    )
                )

                Divider().overlay(PetitStyle.border.opacity(0.35))

                componentRow(
                    title: "DXMT & Runtime Libraries",
                    subtitle: dxmtLibrariesSubtitle,
                    status: viewModel.runtimeInspection.isRuntimeLibrariesInstalled
                        ? (viewModel.needsTemplateUpgrade ? .updateAvailable : .ready)
                        : .missing,
                    sizeText: ByteCountFormatter.string(
                        fromByteCount: viewModel.pinnedTemplateArtifact.expectedByteCount,
                        countStyle: .file
                    )
                )

                Divider().overlay(PetitStyle.border.opacity(0.35))

                componentRow(
                    title: "Proton Launcher Shim",
                    subtitle:
                        "steam-shim (\(viewModel.pinnedSteamShimArtifact.version)) · BSD-3-Clause · Direct launch support",
                    status: viewModel.runtimeInspection.isSteamShimInstalled
                        ? (viewModel.needsSteamShimUpgrade ? .updateAvailable : .ready)
                        : (viewModel.preferences.enableCompatibilityLayer ? .missing : .optional),
                    sizeText: ByteCountFormatter.string(
                        fromByteCount: viewModel.pinnedSteamShimArtifact.expectedByteCount,
                        countStyle: .file
                    )
                )

                Divider().overlay(PetitStyle.border.opacity(0.35))

                componentRow(
                    title: "Isolated Windows 11 Prefix",
                    subtitle: "Clean Wine environment with no Desktop or Documents access",
                    status: viewModel.runtimeInspection.isPrefixInitialized ? .ready : .missing,
                    sizeText: nil
                )
            }
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(PetitStyle.surfaceWell)
            )

            if let progress = viewModel.runtimeProgress, viewModel.isBusy {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(progress.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PetitStyle.inkPrimary)
                        Spacer()
                        Text("\(Int((progress.fractionCompleted * 100).rounded()))%")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(PetitStyle.starGold)
                    }
                    ProgressView(value: progress.fractionCompleted)
                        .tint(PetitStyle.starGold)
                    Text(progress.detail)
                        .font(.caption2)
                        .foregroundStyle(PetitStyle.inkSecondary)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(PetitStyle.surfaceWell)
                )
            }

            HStack {
                if viewModel.runtimeInspection.isPrefixInitialized {
                    Button("Reset Prefix") {
                        viewModel.resetWinePrefix()
                    }
                    .adaptiveGlassButton()
                    .disabled(viewModel.isBusy || viewModel.isGameRunning)
                }

                Spacer()

                Button("Done") {
                    dismiss()
                }
                .adaptiveGlassButton()
                .keyboardShortcut(.cancelAction)

                if viewModel.needsRosettaInstall {
                    Button {
                        viewModel.installRosetta()
                    } label: {
                        Text("Install Rosetta 2")
                            .fontWeight(.semibold)
                            .foregroundStyle(PetitStyle.ctaInk)
                            .padding(.horizontal, 8)
                    }
                    .adaptiveGlassProminentButton()
                    .tint(PetitStyle.starGold)
                    .disabled(viewModel.isBusy)
                } else {
                    Button {
                        viewModel.setupOrUpdateRuntime()
                    } label: {
                        Text(runtimePrimaryActionLabel)
                            .fontWeight(.semibold)
                            .foregroundStyle(PetitStyle.ctaInk)
                            .padding(.horizontal, 8)
                    }
                    .adaptiveGlassProminentButton()
                    .tint(PetitStyle.starGold)
                    .disabled(viewModel.isBusy || viewModel.isGameRunning)
                }
            }
        }
        .padding(22)
        .frame(width: 480)
        .background(PetitStyle.canvas)
        .preferredColorScheme(.dark)
    }

    private var dxmtLibrariesSubtitle: String {
        let templateName: String
        if let installed = viewModel.runtimeInspection.templateVersion,
            !viewModel.needsTemplateUpgrade
        {
            templateName = "Template-\(installed).tar.xz"
        } else {
            templateName = viewModel.pinnedTemplateArtifact.name
        }
        let base =
            "\(templateName) · LGPL-2.1+ · Metal D3D11, GStreamer & libinotify"
        if let dxmt = viewModel.runtimeInspection.dxmtVersion {
            return "DXMT \(dxmt) · \(base)"
        }
        return base
    }

    private var runtimePrimaryActionLabel: String {
        if viewModel.needsRuntimeUpgrade {
            return "Update Runtime"
        }
        if viewModel.needsRuntimeSetup {
            return "Install Runtime"
        }
        return "Verify Runtime"
    }

    private enum ComponentStatus {
        case ready
        case updateAvailable
        case missing
        case optional
    }

    private func componentRow(
        title: String,
        subtitle: String,
        status: ComponentStatus,
        sizeText: String?
    ) -> some View {
        HStack(spacing: 12) {
            statusIcon(for: status)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(PetitStyle.inkPrimary)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(PetitStyle.inkSecondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            if let sizeText {
                Text(sizeText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(PetitStyle.inkMuted)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func statusIcon(for status: ComponentStatus) -> some View {
        switch status {
        case .ready:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(PetitStyle.meadowGreen)
        case .updateAvailable:
            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                .foregroundStyle(PetitStyle.starGold)
        case .missing:
            Image(systemName: "arrow.down.circle")
                .foregroundStyle(PetitStyle.starAmber)
        case .optional:
            Image(systemName: "circle.dashed")
                .foregroundStyle(PetitStyle.inkMuted)
        }
    }
}

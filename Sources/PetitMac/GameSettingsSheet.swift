import PetitMacCore
import SwiftUI

struct GameSettingsSheet: View {
    @Bindable var viewModel: LauncherViewModel
    @Bindable var appUpdater: AppUpdaterController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Petit Planet Settings")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.inkPrimary)

                Spacer()

                Text(viewModel.runtimeSummaryText)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(PetitStyle.inkSecondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(PetitStyle.surfaceTint.opacity(0.6), in: Capsule())
            }

            // Frame Rate Limit & Graphics
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Graphics Backend")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(PetitStyle.inkPrimary)
                    Spacer()
                    Text("DXMT (Metal)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PetitStyle.starGold)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(PetitStyle.starGold.opacity(0.14), in: Capsule())
                }

                Divider().overlay(PetitStyle.border.opacity(0.35))

                HStack {
                    Text("Frame Limit")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(PetitStyle.inkPrimary)
                    Spacer()
                    Picker(
                        "Frame Limit",
                        selection: Binding(
                            get: { viewModel.preferences.frameRateLimit },
                            set: { viewModel.updateFrameRateLimit($0) }
                        )
                    ) {
                        ForEach(FrameRateLimit.allCases) { limit in
                            Text(limit.displayLabel).tag(limit)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                    .disabled(viewModel.isGameRunning)
                }

                Text(
                    "Applied via DXMT's preferredMaxFrameRate on the next launch."
                )
                .font(.caption2)
                .foregroundStyle(PetitStyle.inkMuted)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(PetitStyle.surfaceWell)
            )

            // Display & Sync Toggles
            VStack(spacing: 0) {
                toggleRow(
                    title: "Metal Performance HUD",
                    subtitle: "Displays live FPS, frame time, and GPU stats while playing.",
                    isOn: Binding(
                        get: { viewModel.preferences.enableMetalHUD },
                        set: { viewModel.updateMetalHUD($0) }
                    )
                )

                Divider().overlay(PetitStyle.border.opacity(0.35))

                toggleRow(
                    title: "Retina Resolution (HiDPI)",
                    subtitle: "Renders at native Apple Silicon display resolution.",
                    isOn: Binding(
                        get: { viewModel.preferences.enableRetinaMode },
                        set: { viewModel.updateRetinaMode($0) }
                    )
                )

                Divider().overlay(PetitStyle.border.opacity(0.35))

                toggleRow(
                    title: "MSync Synchronization",
                    subtitle:
                        "Recommended on macOS for smoother frame pacing (uses ESync when off).",
                    isOn: Binding(
                        get: { viewModel.preferences.enableMSync },
                        set: { viewModel.updateMSync($0) }
                    )
                )

                Divider().overlay(PetitStyle.border.opacity(0.35))

                toggleRow(
                    title: "Direct Launch Compatibility",
                    subtitle:
                        "Uses Proton's steam64 shim and temporarily hides vulkan-1.dll so the login captcha renders properly under Wine. Restored automatically on exit.",
                    isOn: Binding(
                        get: { viewModel.preferences.enableCompatibilityLayer },
                        set: { viewModel.updateCompatibilityLayer($0) }
                    )
                )
            }
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(PetitStyle.surfaceWell)
            )

            // Launcher Updates (Sparkle)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Launcher Updates")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(PetitStyle.inkPrimary)
                        Text(
                            appUpdater.isAvailable
                                ? "Petit Mac \(viewModel.appVersionLabel) · Signed updates via GitHub Releases"
                                : "Petit Mac \(viewModel.appVersionLabel) · Run from PetitMac.app to enable auto-updates"
                        )
                        .font(.caption2)
                        .foregroundStyle(PetitStyle.inkSecondary)
                    }

                    Spacer(minLength: 8)

                    Button {
                        if appUpdater.hasPendingRelaunch {
                            appUpdater.installPendingUpdateNow()
                        } else {
                            appUpdater.checkForUpdates()
                        }
                    } label: {
                        Text(appUpdater.hasPendingRelaunch ? "Restart & Update" : "Check Now")
                            .font(.caption.weight(.semibold))
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .disabled(
                        !appUpdater.isAvailable
                            || (!appUpdater.hasPendingRelaunch && !appUpdater.canCheckForUpdates)
                            || viewModel.isBusy || viewModel.isGameRunning
                    )
                }

                if appUpdater.isAvailable {
                    Divider().overlay(PetitStyle.border.opacity(0.35))

                    HStack(spacing: 12) {
                        Text("Automatically check for launcher updates")
                            .font(.caption)
                            .foregroundStyle(PetitStyle.inkPrimary)
                        Spacer()
                        Toggle(
                            "Automatically check for launcher updates",
                            isOn: $appUpdater.automaticallyChecksForUpdates
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(PetitStyle.starGold)
                    }
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(PetitStyle.surfaceWell)
            )

            if viewModel.isGameRunning {
                Label(
                    "Close Petit Planet before changing graphics or compatibility settings.",
                    systemImage: "info.circle"
                )
                .font(.caption2)
                .foregroundStyle(PetitStyle.starAmber)
            }

            HStack {
                if viewModel.isGameInstalled {
                    Button {
                        viewModel.openInstallSheet()
                    } label: {
                        Label("Voice Packs…", systemImage: "waveform")
                    }
                    .adaptiveGlassButton()
                    .disabled(viewModel.isBusy || viewModel.isGameRunning)
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Text("Done")
                        .fontWeight(.semibold)
                        .foregroundStyle(PetitStyle.ctaInk)
                        .padding(.horizontal, 12)
                }
                .adaptiveGlassProminentButton()
                .tint(PetitStyle.starGold)
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 470)
        .background(PetitStyle.canvas)
        .preferredColorScheme(.dark)
    }

    private func toggleRow(
        title: String,
        subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(PetitStyle.inkPrimary)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(PetitStyle.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(PetitStyle.starGold)
                .disabled(viewModel.isGameRunning)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

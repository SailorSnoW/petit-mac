import PetitMacCore
import SwiftUI

struct StorageSheet: View {
    @Bindable var viewModel: LauncherViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Storage & Files")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.inkPrimary)

                Spacer()

                if viewModel.storageSummary.totalManagedBytes > 0 {
                    Text(
                        ByteCountFormatter.string(
                            fromByteCount: viewModel.storageSummary.totalManagedBytes,
                            countStyle: .file
                        )
                    )
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(PetitStyle.inkSecondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(PetitStyle.surfaceTint.opacity(0.6), in: Capsule())
                }

                Button {
                    Task { await viewModel.refreshStorageSummary() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .help("Recalculate storage usage")
            }

            VStack(spacing: 0) {
                storageRow(
                    icon: "gamecontroller.fill",
                    iconColor: PetitStyle.starGold,
                    title: "Petit Planet Game Files",
                    subtitle: viewModel.abbreviatedInstallPath,
                    bytes: viewModel.storageSummary.gameBytes
                )

                Divider().overlay(PetitStyle.border.opacity(0.35))

                storageRow(
                    icon: "shippingbox.fill",
                    iconColor: PetitStyle.starseaBlue,
                    title: "Wine 11 + DXMT Runtime & Prefix",
                    subtitle: viewModel.abbreviatedRuntimePath,
                    bytes: viewModel.storageSummary.runtimeBytes
                )

                Divider().overlay(PetitStyle.border.opacity(0.35))

                storageRow(
                    icon: "tray.full.fill",
                    iconColor: PetitStyle.meadowGreen,
                    title: "Downloads & Artwork Cache",
                    subtitle: "Safe to clear anytime",
                    bytes: viewModel.storageSummary.cacheBytes
                )

                Divider().overlay(PetitStyle.border.opacity(0.35))

                storageRow(
                    icon: "internaldrive",
                    iconColor: PetitStyle.inkSecondary,
                    title: "Available on Volume",
                    subtitle: "Free disk capacity",
                    bytes: viewModel.storageSummary.volumeFreeBytes
                )
            }
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(PetitStyle.surfaceWell)
            )

            // Quick Folder & Maintenance Actions
            HStack(spacing: 8) {
                Button {
                    viewModel.revealGameFolderInFinder()
                } label: {
                    Label("Game Folder", systemImage: "folder")
                        .frame(maxWidth: .infinity)
                }
                .adaptiveGlassButton()

                Button {
                    viewModel.revealRuntimeFolderInFinder()
                } label: {
                    Label("Runtime Folder", systemImage: "shippingbox")
                        .frame(maxWidth: .infinity)
                }
                .adaptiveGlassButton()

                Button {
                    viewModel.clearCaches()
                } label: {
                    Label("Clear Cache", systemImage: "sparkles")
                        .frame(maxWidth: .infinity)
                }
                .adaptiveGlassButton()
                .disabled(viewModel.isBusy)
            }

            if viewModel.isGameInstalled {
                Button {
                    viewModel.verifyAndRepairGame()
                } label: {
                    Label("Verify & Repair Game Files", systemImage: "checkmark.shield")
                        .frame(maxWidth: .infinity)
                }
                .adaptiveGlassButton()
                .disabled(viewModel.isBusy || viewModel.isGameRunning)
            }

            Divider().overlay(PetitStyle.border.opacity(0.4))

            HStack {
                if viewModel.isGameInstalled {
                    Button(role: .destructive) {
                        dismiss()
                        viewModel.isUninstallConfirmationPresented = true
                    } label: {
                        Label("Uninstall Game…", systemImage: "trash")
                    }
                    .adaptiveGlassButton()
                    .disabled(viewModel.isBusy || viewModel.isGameRunning)
                }

                Button(role: .destructive) {
                    dismiss()
                    viewModel.isResetAllConfirmationPresented = true
                } label: {
                    Text("Reset All…")
                }
                .adaptiveGlassButton()
                .disabled(viewModel.isBusy || viewModel.isGameRunning)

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
        .frame(width: 480)
        .background(PetitStyle.canvas)
        .preferredColorScheme(.dark)
        .task {
            await viewModel.refreshStorageSummary()
        }
    }

    private func storageRow(
        icon: String,
        iconColor: Color,
        title: String,
        subtitle: String,
        bytes: Int64
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(iconColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(PetitStyle.inkPrimary)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(PetitStyle.inkMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                .font(.callout.monospacedDigit().weight(.semibold))
                .foregroundStyle(PetitStyle.inkSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

import PetitMacCore
import SwiftUI

struct InstallGameSheet: View {
    @Bindable var viewModel: LauncherViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var freeSpaceBytes: Int64 = 0

    private var selectedVoicesList: [VoiceLanguage] {
        VoiceLanguage.allCases.filter { viewModel.draftSelectedVoices.contains($0) }
    }

    private var estimate: (downloadBytes: Int64, diskBytes: Int64)? {
        guard let build = viewModel.remoteBuild else { return nil }
        if viewModel.isGameInstalled {
            let installedVoices = Set(viewModel.gameRecord.selectedVoices)
            let addedVoices = selectedVoicesList.filter { !installedVoices.contains($0) }
            let downloadBytes = addedVoices.reduce(Int64(0)) { total, voice in
                total + (build.voiceManifest(for: voice)?.compressedTotalBytes ?? 0)
            }
            let diskBytes = addedVoices.reduce(Int64(0)) { total, voice in
                total + (build.voiceManifest(for: voice)?.uncompressedTotalBytes ?? 0)
            }
            return (downloadBytes, diskBytes)
        }
        let full = build.downloadEstimate(voices: selectedVoicesList)
        if viewModel.gameRecord.status == .paused,
            viewModel.draftInstallDirectory.standardizedFileURL
                == viewModel.gameRecord.installDirectoryURL.standardizedFileURL
        {
            let remainingDisk = max(full.diskBytes - viewModel.storageSummary.gameBytes, 0)
            return (full.downloadBytes, remainingDisk)
        }
        return full
    }

    private var hasEnoughDiskSpace: Bool {
        guard let estimate, freeSpaceBytes > 0 else { return true }
        return freeSpaceBytes >= estimate.diskBytes
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(
                    viewModel.isGameInstalled
                        ? "Voice Packs & Location" : "Install Petit Planet"
                )
                .font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(PetitStyle.inkPrimary)

                Spacer()

                if let version = viewModel.remoteVersionTag {
                    Text("Version \(version)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PetitStyle.inkSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(PetitStyle.surfaceTint.opacity(0.6), in: Capsule())
                }
            }

            // Location Section
            VStack(alignment: .leading, spacing: 8) {
                sectionHeader("Location")

                HStack(spacing: 10) {
                    Text(LauncherConfiguration.abbreviatePath(viewModel.draftInstallDirectory.path))
                        .font(.callout.monospaced())
                        .foregroundStyle(PetitStyle.inkPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button("Change…") {
                        viewModel.chooseInstallDirectory()
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .disabled(viewModel.isGameInstalled)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(PetitStyle.surfaceWell)
                )
            }

            // Voice Packs Section
            VStack(alignment: .leading, spacing: 8) {
                sectionHeader("Voice Packs")

                VStack(spacing: 0) {
                    ForEach(Array(VoiceLanguage.allCases.enumerated()), id: \.element.id) {
                        index, voice in
                        if index > 0 {
                            Divider()
                                .overlay(PetitStyle.border.opacity(0.35))
                        }
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(voice.displayName)
                                    .font(.callout.weight(.medium))
                                    .foregroundStyle(PetitStyle.inkPrimary)
                                if let descriptor = viewModel.remoteBuild?.voiceManifest(for: voice)
                                {
                                    Text(
                                        ByteCountFormatter.string(
                                            fromByteCount: descriptor.compressedTotalBytes,
                                            countStyle: .file
                                        )
                                    )
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(PetitStyle.inkMuted)
                                }
                            }
                            Spacer()
                            Toggle(
                                voice.displayName,
                                isOn: Binding(
                                    get: { viewModel.draftSelectedVoices.contains(voice) },
                                    set: { isOn in
                                        if isOn {
                                            viewModel.draftSelectedVoices.insert(voice)
                                        } else if viewModel.draftSelectedVoices.count > 1 {
                                            viewModel.draftSelectedVoices.remove(voice)
                                        }
                                    }
                                )
                            )
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .tint(PetitStyle.starGold)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(PetitStyle.surfaceWell)
                )

                Text(
                    "Choose at least one voice pack. Downloads come directly from HoYoverse's official Sophon CDN."
                )
                .font(.caption2)
                .foregroundStyle(PetitStyle.inkMuted)
            }

            // Disk Space Summary
            VStack(spacing: 8) {
                if let estimate {
                    summaryRow(
                        viewModel.isGameInstalled ? "Additional download" : "Download",
                        value: estimate.downloadBytes == 0
                            ? "None (verify only)"
                            : "about \(ByteCountFormatter.string(fromByteCount: estimate.downloadBytes, countStyle: .file))"
                    )
                    Divider().overlay(PetitStyle.border.opacity(0.3))
                    summaryRow(
                        viewModel.isGameInstalled ? "Additional space needed" : "Needs on disk",
                        value: estimate.diskBytes == 0
                            ? "None"
                            : "about \(ByteCountFormatter.string(fromByteCount: estimate.diskBytes, countStyle: .file))"
                    )
                    Divider().overlay(PetitStyle.border.opacity(0.3))
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Fetching download size from HoYoverse servers…")
                            .font(.caption)
                            .foregroundStyle(PetitStyle.inkSecondary)
                        Spacer()
                    }
                }

                summaryRow(
                    "Free on this volume",
                    value: ByteCountFormatter.string(
                        fromByteCount: freeSpaceBytes,
                        countStyle: .file
                    ),
                    valueColor: hasEnoughDiskSpace ? PetitStyle.inkSecondary : PetitStyle.coral
                )
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(PetitStyle.surfaceWell)
            )

            if !hasEnoughDiskSpace {
                Label(
                    "Not enough free space on the selected volume.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(PetitStyle.coral)
            }

            // Footer Actions
            HStack {
                if !viewModel.isGameInstalled {
                    Button("Use Existing Installation…") {
                        viewModel.chooseExistingInstallationFolder()
                    }
                    .adaptiveGlassButton()
                }

                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .adaptiveGlassButton()
                .keyboardShortcut(.cancelAction)

                Button {
                    viewModel.startInstallFromSheet()
                } label: {
                    Text(viewModel.isGameInstalled ? "Apply & Verify" : "Install")
                        .fontWeight(.semibold)
                        .foregroundStyle(PetitStyle.ctaInk)
                        .padding(.horizontal, 10)
                }
                .adaptiveGlassProminentButton()
                .tint(PetitStyle.starGold)
                .disabled(selectedVoicesList.isEmpty || !hasEnoughDiskSpace || viewModel.isBusy)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 470)
        .background(PetitStyle.canvas)
        .preferredColorScheme(.dark)
        .task(id: viewModel.draftInstallDirectory) {
            let dir = viewModel.draftInstallDirectory
            freeSpaceBytes = await Task.detached(priority: .utility) {
                StorageInspector.availableCapacity(for: dir)
            }.value
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(PetitStyle.inkSecondary)
    }

    private func summaryRow(
        _ label: String,
        value: String,
        valueColor: Color = PetitStyle.inkSecondary
    ) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(PetitStyle.inkPrimary)
            Spacer()
            Text(value)
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundStyle(valueColor)
        }
    }
}

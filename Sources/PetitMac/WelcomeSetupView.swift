import PetitMacCore
import SwiftUI

struct WelcomeSetupView: View {
    @Bindable var viewModel: LauncherViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                heroCard
                if viewModel.systemStatus.isVirtualMachine {
                    virtualMachineWarningCard
                }
                readinessCard
            }
            .padding(.vertical, 1)
        }
        .clipped()
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.automatic)
    }

    private var virtualMachineWarningCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "desktopcomputer.trianglebadge.exclamationmark")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(PetitStyle.starAmber)
                .frame(width: 30, height: 30)
                .background(PetitStyle.starAmber.opacity(0.16), in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text("Virtual Machine Detected")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.inkPrimary)
                Text(
                    "macOS VMs use a paravirtualized GPU without full Metal/DXMT support. HoYoPlay and Petit Planet require a physical Apple Silicon Mac."
                )
                .font(.caption)
                .foregroundStyle(PetitStyle.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(13)
        .adaptiveGlassCard(
            cornerRadius: 16,
            tint: PetitStyle.starAmber.opacity(0.14),
            borderColor: PetitStyle.starAmber.opacity(0.45)
        )
    }

    private var heroCard: some View {
        VStack(spacing: 10) {
            PetitPlanetEmblem(size: 48, isActive: false)
                .padding(.top, 2)

            VStack(spacing: 4) {
                Text("Play Petit Planet on Mac")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(PetitStyle.inkPrimary)

                Text(
                    "Guided setup using open-source Wine 11 + DXMT and the official HoYoPlay launcher. No Terminal required."
                )
                .font(.callout)
                .foregroundStyle(PetitStyle.inkSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 420)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 15)
        .adaptiveGlassCard(cornerRadius: 20, tint: PetitStyle.surface.opacity(0.38))
    }

    private var readinessCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            readinessRow(
                icon: macStatusIcon,
                iconColor: macStatusColor,
                title: "This Mac",
                detail: macStatusDetail
            )

            Divider()
                .overlay(PetitStyle.border.opacity(0.4))

            readinessRow(
                icon: "checkmark.shield.fill",
                iconColor: PetitStyle.starseaBlue,
                title: "Verified Components",
                detail: "Downloads official Wine 11 + DXMT with SHA-256 checks"
            )

            Divider()
                .overlay(PetitStyle.border.opacity(0.4))

            readinessRow(
                icon: "app.badge.checkmark.fill",
                iconColor: PetitStyle.starGold,
                title: "Official HoYoPlay Client",
                detail: "Unmodified Windows launcher — no patches or game files bundled"
            )

            Divider()
                .overlay(PetitStyle.border.opacity(0.4))

            Button {
                withAnimation(.snappy(duration: 0.25)) {
                    viewModel.showWelcomeStepsDisclosure.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(
                        systemName: viewModel.showWelcomeStepsDisclosure
                            ? "chevron.down" : "chevron.right"
                    )
                    .font(.caption2.weight(.semibold))
                    .frame(width: 12)
                    Text("What will be set up (\(viewModel.steps.count) steps)")
                        .font(.caption.weight(.medium))
                    Spacer()
                }
                .foregroundStyle(PetitStyle.inkSecondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Toggle setup steps preview")

            if viewModel.showWelcomeStepsDisclosure {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(viewModel.steps.enumerated()), id: \.element.id) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(index + 1).")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(PetitStyle.inkMuted)
                                .frame(width: 16, alignment: .trailing)
                            Text(step.id.friendlyTitle)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(PetitStyle.inkPrimary)
                            Text("— \(step.id.friendlySubtitle)")
                                .font(.caption2)
                                .foregroundStyle(PetitStyle.inkSecondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(PetitStyle.surfaceWell.opacity(0.75))
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(15)
        .adaptiveGlassCard(cornerRadius: 18, tint: PetitStyle.surface.opacity(0.32))
    }

    private func readinessRow(
        icon: String,
        iconColor: Color,
        title: String,
        detail: String
    ) -> some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: 24, height: 24)
                .background(iconColor.opacity(0.14), in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(PetitStyle.inkPrimary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(PetitStyle.inkSecondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
    }

    private var macStatusIcon: String {
        if !viewModel.systemStatus.isMacOSSupported {
            return "exclamationmark.triangle.fill"
        }
        if viewModel.needsRosettaInstall {
            return "arrow.down.circle.fill"
        }
        return "checkmark.circle.fill"
    }

    private var macStatusColor: Color {
        if !viewModel.systemStatus.isMacOSSupported {
            return PetitStyle.coral
        }
        if viewModel.needsRosettaInstall {
            return PetitStyle.starAmber
        }
        return PetitStyle.meadowGreen
    }

    private var macStatusDetail: String {
        let arch = viewModel.systemStatus.isAppleSilicon ? "Apple Silicon" : "Intel"
        if !viewModel.systemStatus.isMacOSSupported {
            return
                "macOS 14.6 or later is required (currently \(viewModel.systemStatus.macOSVersion))"
        }
        if viewModel.needsRosettaInstall {
            return
                "macOS \(viewModel.systemStatus.macOSVersion) · \(arch) — Rosetta 2 is required first"
        }
        let rosetta = viewModel.systemStatus.isAppleSilicon ? " · Rosetta 2 ready" : ""
        return "macOS \(viewModel.systemStatus.macOSVersion) · \(arch)\(rosetta)"
    }
}

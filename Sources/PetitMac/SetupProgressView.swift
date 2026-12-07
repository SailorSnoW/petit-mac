import PetitMacCore
import SwiftUI

struct SetupProgressView: View {
    @Bindable var viewModel: LauncherViewModel
    @State private var isDropTargeted = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if viewModel.systemStatus.isVirtualMachine {
                    virtualMachineWarningCallout
                }

                if viewModel.isWaitingForHoYoPlayWindow {
                    hoyoPlayWindowCallout
                }

                setupStepsCard

                if viewModel.shouldShowHoYoPlayCard {
                    hoyoPlayManualCard
                }
            }
            .padding(.vertical, 1)
        }
        .clipped()
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.automatic)
    }

    private var virtualMachineWarningCallout: some View {
        HStack(spacing: 12) {
            Image(systemName: "desktopcomputer.trianglebadge.exclamationmark")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(PetitStyle.starAmber)
                .frame(width: 30, height: 30)
                .background(PetitStyle.starAmber.opacity(0.16), in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text("Running inside a macOS VM")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.inkPrimary)
                Text(
                    "Paravirtualized GPUs lack full Metal/DXMT support — HoYoPlay or Petit Planet may fail to open."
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

    private var hoyoPlayWindowCallout: some View {
        HStack(spacing: 12) {
            Image(systemName: "macwindow.badge.plus")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(PetitStyle.starGold)
                .frame(width: 32, height: 32)
                .background(PetitStyle.starGold.opacity(0.16), in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text("Complete setup in the HoYoPlay window")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.inkPrimary)
                Text(
                    "Follow the official installer prompts in the popup window, then close HoYoPlay to finish."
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
            tint: PetitStyle.starGold.opacity(0.14),
            borderColor: PetitStyle.starGold.opacity(0.45)
        )
    }

    private var setupStepsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Setup Progress")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.inkPrimary)

                Spacer()

                Text("\(viewModel.completedStepCount) of \(viewModel.steps.count) complete")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(PetitStyle.inkSecondary)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 6) {
                ForEach(Array(viewModel.steps.enumerated()), id: \.element.id) { index, step in
                    StepRowView(index: index + 1, step: step)
                }
            }
        }
        .padding(14)
        .adaptiveGlassCard(cornerRadius: 18, tint: PetitStyle.surface.opacity(0.32))
    }

    private var hoyoPlayManualCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(PetitStyle.starAmber)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Provide the Official HoYoPlay Installer")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(PetitStyle.inkPrimary)
                    Text("Automatic download was unavailable — complete this step manually.")
                        .font(.caption2)
                        .foregroundStyle(PetitStyle.inkSecondary)
                }

                Spacer()

                Button {
                    viewModel.recheckDownloadsFolder()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .help("Check Downloads folder again")
                .accessibilityLabel("Check Downloads folder for HoYoPlay installer")
            }

            if let detected = viewModel.detectedInstallerURL {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(PetitStyle.meadowGreen)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Found in Downloads")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(PetitStyle.meadowGreen)
                        Text(detected.lastPathComponent)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(PetitStyle.inkPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button {
                        viewModel.runHoYoPlayInstaller(installerURL: detected)
                    } label: {
                        Label("Install Now", systemImage: "play.fill")
                    }
                    .adaptiveGlassProminentButton()
                    .tint(PetitStyle.starGold)
                    .foregroundStyle(PetitStyle.ctaInk)
                    .controlSize(.small)
                    .disabled(viewModel.isBusy)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(PetitStyle.meadowGreen.opacity(0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(PetitStyle.meadowGreen.opacity(0.35), lineWidth: 1)
                        )
                )
            }

            HStack(spacing: 10) {
                Button {
                    viewModel.openHoYoPlayPortal()
                } label: {
                    Label("1. Download HoYoPlay", systemImage: "arrow.up.right.square")
                }
                .adaptiveGlassButton()
                .controlSize(.small)

                Button {
                    viewModel.isFileImporterPresented = true
                } label: {
                    Label("2. Choose .exe…", systemImage: "doc.badge.plus")
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .disabled(viewModel.isBusy)

                Spacer()

                HStack(spacing: 5) {
                    Image(systemName: "arrow.down.doc")
                        .font(.caption2)
                    Text(isDropTargeted ? "Release to install" : "or drop .exe here")
                        .font(.caption2.weight(isDropTargeted ? .semibold : .regular))
                }
                .foregroundStyle(isDropTargeted ? PetitStyle.starGold : PetitStyle.inkSecondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        isDropTargeted
                            ? PetitStyle.starGold.opacity(0.16)
                            : PetitStyle.surfaceWell.opacity(0.65)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(
                                isDropTargeted
                                    ? PetitStyle.starGold : PetitStyle.border.opacity(0.75),
                                style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                            )
                    )
            )
        }
        .padding(14)
        .adaptiveGlassCard(
            cornerRadius: 18,
            tint: isDropTargeted
                ? PetitStyle.starGold.opacity(0.20) : PetitStyle.starAmber.opacity(0.12),
            borderColor: isDropTargeted ? PetitStyle.starGold : PetitStyle.starAmber.opacity(0.45)
        )
        .dropDestination(for: URL.self) { items, _ in
            guard !viewModel.isBusy && !viewModel.isGameRunning, let url = items.first else {
                return false
            }
            guard url.pathExtension.lowercased() == "exe" else {
                viewModel.reportError(
                    "\"\(url.lastPathComponent)\" is not a Windows installer (.exe)."
                )
                return false
            }
            viewModel.runHoYoPlayInstaller(installerURL: url)
            return true
        } isTargeted: { targeted in
            isDropTargeted = targeted && !viewModel.isBusy
        }
    }
}

private struct StepRowView: View {
    let index: Int
    let step: SetupStepState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                statusBadge
                    .frame(width: 22, height: 22)

                Text(step.id.friendlyTitle)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(titleColor)

                Spacer(minLength: 8)

                Text(detailText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(detailColor)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            if case .inProgress(let progress, _) = step.status {
                if let progress {
                    ProgressView(value: progress)
                        .tint(PetitStyle.starGold)
                        .progressViewStyle(.linear)
                        .padding(.leading, 32)
                } else {
                    ProgressView()
                        .tint(PetitStyle.starGold)
                        .progressViewStyle(.linear)
                        .padding(.leading, 32)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(rowBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(rowBorder, lineWidth: 1)
                )
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(step.id.friendlyTitle), \(detailText)")
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch step.status {
        case .pending:
            ZStack {
                Circle()
                    .fill(PetitStyle.surfaceTint.opacity(0.65))
                Text("\(index)")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(PetitStyle.inkMuted)
            }
        case .inProgress:
            ProgressView()
                .controlSize(.small)
                .scaleEffect(0.75)
        case .waitingForUser:
            Image(systemName: "hand.tap.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(PetitStyle.starAmber)
                .frame(width: 22, height: 22)
                .background(PetitStyle.starAmber.opacity(0.18), in: Circle())
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(PetitStyle.meadowGreen)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(PetitStyle.coral)
        }
    }

    private var titleColor: Color {
        switch step.status {
        case .pending:
            PetitStyle.inkSecondary
        default:
            PetitStyle.inkPrimary
        }
    }

    private var rowBackground: Color {
        switch step.status {
        case .inProgress:
            PetitStyle.starGold.opacity(0.12)
        case .waitingForUser:
            PetitStyle.starAmber.opacity(0.11)
        case .failed:
            PetitStyle.coral.opacity(0.12)
        default:
            PetitStyle.surfaceWell.opacity(0.55)
        }
    }

    private var rowBorder: Color {
        switch step.status {
        case .inProgress:
            PetitStyle.starGold.opacity(0.32)
        case .waitingForUser:
            PetitStyle.starAmber.opacity(0.32)
        case .failed:
            PetitStyle.coral.opacity(0.35)
        default:
            .clear
        }
    }

    private var detailText: String {
        switch step.status {
        case .pending:
            "Waiting"
        case .inProgress(_, let detail),
            .waitingForUser(let detail),
            .completed(let detail):
            detail
        case .failed(let message):
            message
        }
    }

    private var detailColor: Color {
        switch step.status {
        case .failed:
            PetitStyle.coral
        case .waitingForUser:
            PetitStyle.starAmber
        case .inProgress:
            PetitStyle.starGold
        case .completed:
            PetitStyle.inkSecondary
        case .pending:
            PetitStyle.inkMuted
        }
    }
}

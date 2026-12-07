import PetitMacCore
import SwiftUI

struct DiagnosticsSheet: View {
    private enum LogFilter: String, CaseIterable {
        case all = "All"
        case issues = "Issues"
    }

    @Bindable var viewModel: LauncherViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var filter: LogFilter = .all
    @State private var didCopy = false
    @State private var copyFeedbackTask: Task<Void, Never>?

    private var filteredLogs: [LogEntry] {
        switch filter {
        case .all:
            viewModel.logs
        case .issues:
            viewModel.logs.filter { $0.level == .warning || $0.level == .error }
        }
    }

    private var issueCount: Int {
        viewModel.logs.count { $0.level == .warning || $0.level == .error }
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Label("Diagnostics & Activity Logs", systemImage: "stethoscope")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.inkPrimary)

                Spacer()

                Picker("Log Filter", selection: $filter) {
                    Text("All (\(viewModel.logs.count))").tag(LogFilter.all)
                    Text("Issues (\(issueCount))").tag(LogFilter.issues)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 170)

                Button {
                    viewModel.copyLogsToPasteboard()
                    didCopy = true
                    copyFeedbackTask?.cancel()
                    copyFeedbackTask = Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        guard !Task.isCancelled else { return }
                        didCopy = false
                    }
                } label: {
                    Label(
                        didCopy ? "Copied" : "Copy",
                        systemImage: didCopy ? "checkmark" : "doc.on.doc"
                    )
                }
                .adaptiveGlassButton()
                .disabled(viewModel.logs.isEmpty)

                Button("Clear") {
                    viewModel.clearLogs()
                }
                .adaptiveGlassButton()
                .disabled(viewModel.logs.isEmpty)

                Button {
                    dismiss()
                } label: {
                    Text("Done")
                        .fontWeight(.semibold)
                        .foregroundStyle(PetitStyle.ctaInk)
                        .padding(.horizontal, 8)
                }
                .adaptiveGlassProminentButton()
                .tint(PetitStyle.starGold)
                .keyboardShortcut(.cancelAction)
            }

            // Environment Summary Strip
            HStack(spacing: 14) {
                envChip(
                    label: "App",
                    value: viewModel.appDetailedVersionLabel
                )
                envChip(
                    label: "macOS",
                    value: viewModel.systemStatus.macOSVersion
                )
                envChip(
                    label: "Arch",
                    value: viewModel.systemStatus.isAppleSilicon
                        ? (viewModel.systemStatus.isRosettaInstalled
                            ? "Apple Silicon · Rosetta 2" : "Apple Silicon (No Rosetta)")
                        : "Intel"
                )
                envChip(
                    label: "Runtime",
                    value: viewModel.runtimeInspection.isWineInstalled
                        ? viewModel.runtimeDiagnosticsText : "Not installed"
                )
                envChip(
                    label: "Game",
                    value: viewModel.installedVersionBadge ?? "Not installed"
                )
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(PetitStyle.surfaceWell)
            )

            // Log Stream
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        if filteredLogs.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "text.alignleft")
                                    .font(.title2)
                                    .foregroundStyle(PetitStyle.inkMuted)
                                Text(
                                    filter == .issues
                                        ? "No warnings or errors recorded."
                                        : "Activity logs will appear here during downloads, runtime setup, or gameplay."
                                )
                                .font(.caption)
                                .foregroundStyle(PetitStyle.inkSecondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 64)
                        } else {
                            ForEach(filteredLogs) { entry in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(entry.formattedTimestamp)
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(PetitStyle.inkMuted)

                                    Text(levelTag(for: entry.level))
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundStyle(color(for: entry.level))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(
                                            color(for: entry.level).opacity(0.15),
                                            in: RoundedRectangle(
                                                cornerRadius: 4,
                                                style: .continuous
                                            )
                                        )

                                    Text(entry.message)
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(PetitStyle.inkPrimary)
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .id(entry.id)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                }
                .background(
                    PetitStyle.surfaceWell,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(PetitStyle.border.opacity(0.45), lineWidth: 1)
                )
                .onChange(of: filteredLogs.last?.id, initial: true) { _, lastID in
                    if let lastID {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
        }
        .padding(20)
        .frame(minWidth: 660, minHeight: 440)
        .background(PetitStyle.canvas)
        .preferredColorScheme(.dark)
        .onDisappear {
            copyFeedbackTask?.cancel()
            copyFeedbackTask = nil
        }
    }

    private func envChip(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased())
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(PetitStyle.inkMuted)
            Text(value)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(PetitStyle.inkPrimary)
        }
    }

    private func levelTag(for level: LogEntry.Level) -> String {
        switch level {
        case .info:
            "INFO"
        case .command:
            "CMD "
        case .warning:
            "WARN"
        case .error:
            "ERR "
        }
    }

    private func color(for level: LogEntry.Level) -> Color {
        switch level {
        case .info:
            PetitStyle.inkSecondary
        case .command:
            PetitStyle.starseaBlue
        case .warning:
            PetitStyle.starAmber
        case .error:
            PetitStyle.coral
        }
    }
}

import PetitMacCore
import SwiftUI

struct LogsSheetView: View {
    private enum LogFilter: String, CaseIterable {
        case all = "All"
        case issues = "Issues"
    }

    @Bindable var viewModel: LauncherViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var filter: LogFilter = .all
    @State private var didCopy = false

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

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
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Label("Activity Logs", systemImage: "terminal")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(PetitStyle.inkPrimary)

                Picker("Log Filter", selection: $filter) {
                    Text("All (\(viewModel.logs.count))").tag(LogFilter.all)
                    Text("Issues (\(issueCount))").tag(LogFilter.issues)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 170)

                Spacer()

                Button {
                    viewModel.copyLogsToPasteboard()
                    didCopy = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.6))
                        didCopy = false
                    }
                } label: {
                    Label(
                        didCopy ? "Copied" : "Copy",
                        systemImage: didCopy ? "checkmark" : "doc.on.doc")
                }
                .adaptiveGlassButton()
                .disabled(viewModel.logs.isEmpty)

                Button("Clear") {
                    viewModel.clearLogs()
                }
                .adaptiveGlassButton()
                .disabled(viewModel.logs.isEmpty)

                Button("Done") {
                    dismiss()
                }
                .adaptiveGlassProminentButton()
                .tint(PetitStyle.starGold)
                .foregroundStyle(PetitStyle.ctaInk)
                .keyboardShortcut(.cancelAction)
            }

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
                                        : "Activity logs will appear here during setup or gameplay."
                                )
                                .font(.caption)
                                .foregroundStyle(PetitStyle.inkSecondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 60)
                        } else {
                            ForEach(filteredLogs) { entry in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(Self.timeFormatter.string(from: entry.timestamp))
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
                                                cornerRadius: 4, style: .continuous)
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
                .onChange(of: filteredLogs.count) { _, _ in
                    if let last = filteredLogs.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
        .padding(18)
        .frame(minWidth: 580, minHeight: 380)
        .background(PetitStyle.canvas)
        .preferredColorScheme(.dark)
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

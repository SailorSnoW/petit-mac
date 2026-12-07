import AppKit
import PetitMacCore
import SwiftUI

enum PetitMacSceneID {
    static let mainWindow = "main"
}

@MainActor
final class PetitMacAppDelegate: NSObject, NSApplicationDelegate {
    var onWillTerminate: (() -> Void)?

    func applicationWillTerminate(_ notification: Notification) {
        onWillTerminate?()
    }
}

@main
struct PetitMacApp: App {
    @NSApplicationDelegateAdaptor(PetitMacAppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @State private var viewModel = LauncherViewModel()

    var body: some Scene {
        Window("Petit Mac", id: PetitMacSceneID.mainWindow) {
            MainWindowView(viewModel: viewModel)
                .task {
                    let model = viewModel
                    appDelegate.onWillTerminate = { [weak model] in
                        model?.prepareForTermination()
                    }
                    NSApp.setActivationPolicy(.regular)
                    if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
                        window.isMovableByWindowBackground = true
                        window.titlebarAppearsTransparent = true
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1080, height: 640)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Game Settings…") {
                    focusMainWindow()
                    viewModel.activeSheet = .settings
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandGroup(after: .appInfo) {
                Divider()
                Button("Runtime & Wine…") {
                    focusMainWindow()
                    viewModel.activeSheet = .runtime
                }

                Button("Storage & Files…") {
                    focusMainWindow()
                    viewModel.activeSheet = .storage
                }

                Button("Diagnostics & Logs…") {
                    focusMainWindow()
                    viewModel.activeSheet = .diagnostics
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Button("Reveal Game Folder in Finder") {
                    viewModel.revealGameFolderInFinder()
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Button("Refresh Updates & News") {
                    viewModel.refreshState()
                    Task { await viewModel.refreshMetadata(force: true) }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(viewModel.isBusy)
            }

            CommandMenu("Game") {
                if viewModel.isGameRunning {
                    Button("Stop Game") {
                        viewModel.stopGame()
                    }
                    .keyboardShortcut(".", modifiers: .command)
                } else {
                    Button("Play Petit Planet") {
                        viewModel.launchGame()
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(viewModel.primaryAction != .play)
                }

                Divider()

                Button("Verify & Repair Files") {
                    focusMainWindow()
                    viewModel.verifyAndRepairGame()
                }
                .disabled(!viewModel.isGameInstalled || viewModel.isBusy || viewModel.isGameRunning)
            }
        }

        MenuBarExtra {
            MenuBarStatusView(viewModel: viewModel)
        } label: {
            Label("Petit Mac", systemImage: viewModel.menuBarSymbolName)
        }
        .menuBarExtraStyle(.window)
    }

    private func focusMainWindow() {
        openWindow(id: PetitMacSceneID.mainWindow)
        NSApp.activate(ignoringOtherApps: true)
    }
}

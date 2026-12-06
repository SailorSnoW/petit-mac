import AppKit
import PetitMacCore
import SwiftUI

@main
struct PetitMacApp: App {
    @State private var viewModel = LauncherViewModel()

    var body: some Scene {
        WindowGroup("Petit Mac") {
            MainWindowView(viewModel: viewModel)
                .task {
                    NSApp.setActivationPolicy(.regular)
                    if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
                        window.isMovableByWindowBackground = true
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 580, height: 580)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Options…") {
                    viewModel.isSettingsPopoverPresented.toggle()
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandGroup(after: .appInfo) {
                Divider()
                Button("Activity Logs…") {
                    viewModel.isLogsSheetPresented = true
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Button("Reveal Game Folder in Finder") {
                    viewModel.revealWrapperInFinder()
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Button("Refresh Status") {
                    viewModel.refreshState()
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
                    Button("Launch Petit Planet") {
                        viewModel.launchGame()
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!viewModel.isReadyToPlay || viewModel.isBusy)
                }
            }
        }

        MenuBarExtra {
            MenuBarStatusView(viewModel: viewModel)
        } label: {
            Label("Petit Mac", systemImage: viewModel.menuBarSymbolName)
        }
        .menuBarExtraStyle(.window)
    }
}

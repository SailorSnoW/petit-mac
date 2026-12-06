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
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 560, height: 500)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Vérifier les mises à jour") {
                    viewModel.checkForUpdates()
                }
                .keyboardShortcut("u", modifiers: [.command])
                .disabled(!viewModel.isReadyToPlay || viewModel.isBusy)

                Button("Afficher les logs") {
                    viewModel.isLogsSheetPresented = true
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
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

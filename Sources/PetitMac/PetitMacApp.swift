import AppKit
import PetitMacCore
import SwiftUI

@main
struct PetitMacApp: App {
    @State private var viewModel = LauncherViewModel()
    @State private var islandController: StatusIslandController?

    var body: some Scene {
        WindowGroup("Petit Mac") {
            MainWindowView(viewModel: viewModel)
                .task {
                    setupIslandIfNeeded()
                }
                .onChange(of: viewModel.showStatusIsland) { _, visible in
                    islandController?.setVisible(visible)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 720, height: 720)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(
                    viewModel.showStatusIsland
                        ? "Masquer l'îlot flottant" : "Afficher l'îlot flottant"
                ) {
                    viewModel.showStatusIsland.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])

                Button("Afficher les logs en direct") {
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

    @MainActor
    private func setupIslandIfNeeded() {
        NSApp.setActivationPolicy(.regular)
        if islandController == nil {
            let controller = StatusIslandController(viewModel: viewModel)
            islandController = controller
            controller.setVisible(viewModel.showStatusIsland)
        }
    }
}

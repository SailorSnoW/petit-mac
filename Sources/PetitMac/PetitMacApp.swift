import PetitMacCore
import SwiftUI

@main
struct PetitMacApp: App {
    private let configuration = LauncherConfiguration.defaultConfiguration

    var body: some Scene {
        WindowGroup("Petit Mac") {
            ContentView(configuration: configuration)
        }
        .windowResizability(.contentSize)
    }
}

private struct ContentView: View {
    let configuration: LauncherConfiguration

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Petit Mac")
                .font(.title2.bold())
            Text("Unofficial macOS launcher foundation for Petit Planet.")
                .foregroundStyle(.secondary)
            Text("Target wrapper: \(configuration.wrapperName)")
                .font(.footnote.monospaced())
        }
        .padding(24)
        .frame(minWidth: 380)
    }
}

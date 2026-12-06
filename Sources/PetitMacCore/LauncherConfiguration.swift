import Foundation

public struct LauncherConfiguration: Sendable, Equatable {
    public let wrapperName: String
    public let launcherExecutablePath: String
    public let enableMetalHUD: Bool
    public let enableMSync: Bool

    public static let defaultConfiguration = LauncherConfiguration(
        wrapperName: "PetitPlanet.app",
        launcherExecutablePath: "/Program Files/HoYoPlay/launcher.exe",
        enableMetalHUD: false,
        enableMSync: true
    )

    public init(
        wrapperName: String,
        launcherExecutablePath: String,
        enableMetalHUD: Bool,
        enableMSync: Bool
    ) {
        self.wrapperName = wrapperName
        self.launcherExecutablePath = launcherExecutablePath
        self.enableMetalHUD = enableMetalHUD
        self.enableMSync = enableMSync
    }
}

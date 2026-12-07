import Foundation

public struct UpstreamArtifact: Sendable, Equatable {
    public let name: String
    public let version: String
    public let url: URL
    public let expectedByteCount: Int64
    public let sha256: String

    public init(
        name: String,
        version: String,
        url: URL,
        expectedByteCount: Int64,
        sha256: String
    ) {
        self.name = name
        self.version = version
        self.url = url
        self.expectedByteCount = expectedByteCount
        self.sha256 = sha256
    }
}

public struct LauncherConfiguration: Sendable, Equatable {
    public let wrapperName: String
    public let bundleIdentifier: String
    public let launcherExecutablePath: String
    public let enableMetalHUD: Bool
    public let enableMSync: Bool
    public let enableRetinaMode: Bool
    public let templateArtifact: UpstreamArtifact
    public let engineArtifact: UpstreamArtifact
    public let winetricksArtifact: UpstreamArtifact
    public let hoyoPlayInstallerURL: URL
    public let hoyoPlayPortalURL: URL

    public var bundleName: String {
        if wrapperName.lowercased().hasSuffix(".app") {
            return String(wrapperName.dropLast(4))
        }
        return wrapperName
    }

    public static let defaultHoYoPlayInstallerURL = URL(
        string:
            "https://sg-public-api.hoyoverse.com/event/download_porter/link/hyg_global/official/pc_default"
    )!

    public static let pinnedTemplate = UpstreamArtifact(
        name: "Template-1.0.29.tar.xz",
        version: "1.0.29",
        url: URL(
            string:
                "https://github.com/Sikarugir-App/Template/releases/download/v1.0/Template-1.0.29.tar.xz"
        )!,
        expectedByteCount: 95_811_820,
        sha256: "3604e2b9cecca69d8251d4e6104bff509e754b39e3b9d0bfb6b8c96294f505f4"
    )

    public static let pinnedEngine = UpstreamArtifact(
        name: "WS12WineSikarugir11.0_1.tar.xz",
        version: "11.0_1",
        url: URL(
            string:
                "https://github.com/Sikarugir-App/Engines/releases/download/v1.0/WS12WineSikarugir11.0_1.tar.xz"
        )!,
        expectedByteCount: 167_322_744,
        sha256: "67e29fb3d74f363af39c69ba11f9b13a79812c5db07cf4748672658e4a200a0e"
    )

    public static let pinnedWinetricks = UpstreamArtifact(
        name: "winetricks-bbdf2b7d",
        version: "bbdf2b7d",
        url: URL(
            string:
                "https://raw.githubusercontent.com/Sikarugir-App/winetricks/bbdf2b7d227d4b0f30b01a1e4668f35612a4cd45/src/winetricks"
        )!,
        expectedByteCount: 812_091,
        sha256: "24d4ce89419fa883c466bf34a6ffd6229cd0cc862fca6a98182bc6ca550611a5"
    )

    public static let pinnedSteamShim = UpstreamArtifact(
        name: "steam-shim-proton-10.0-4.zip",
        version: "proton-10.0-4",
        url: URL(
            string:
                "https://github.com/deruta74/MacGacha/releases/download/steam-shim-proton-10.0-4/steam-shim-proton-10.0-4.zip"
        )!,
        expectedByteCount: 44_476,
        sha256: "eddf914ec42e5386edac2ec6bd84fcb46c3dd2fb03e8b3008d5586bfacb3e8f4"
    )

    public static let defaultConfiguration = LauncherConfiguration(
        wrapperName: "PetitPlanet.app",
        bundleIdentifier: "dev.petitmac.PetitPlanet",
        launcherExecutablePath: "/Program Files/HoYoPlay/launcher.exe",
        enableMetalHUD: false,
        enableMSync: true,
        enableRetinaMode: true,
        templateArtifact: pinnedTemplate,
        engineArtifact: pinnedEngine,
        winetricksArtifact: pinnedWinetricks,
        hoyoPlayInstallerURL: defaultHoYoPlayInstallerURL,
        hoyoPlayPortalURL: URL(string: "https://hoyoplay.hoyoverse.com")!
    )

    public init(
        wrapperName: String,
        bundleIdentifier: String = "dev.petitmac.PetitPlanet",
        launcherExecutablePath: String,
        enableMetalHUD: Bool,
        enableMSync: Bool,
        enableRetinaMode: Bool = true,
        templateArtifact: UpstreamArtifact = LauncherConfiguration.pinnedTemplate,
        engineArtifact: UpstreamArtifact = LauncherConfiguration.pinnedEngine,
        winetricksArtifact: UpstreamArtifact = LauncherConfiguration.pinnedWinetricks,
        hoyoPlayInstallerURL: URL = LauncherConfiguration.defaultHoYoPlayInstallerURL,
        hoyoPlayPortalURL: URL = URL(string: "https://hoyoplay.hoyoverse.com")!
    ) {
        self.wrapperName = wrapperName
        self.bundleIdentifier = bundleIdentifier
        self.launcherExecutablePath = launcherExecutablePath
        self.enableMetalHUD = enableMetalHUD
        self.enableMSync = enableMSync
        self.enableRetinaMode = enableRetinaMode
        self.templateArtifact = templateArtifact
        self.engineArtifact = engineArtifact
        self.winetricksArtifact = winetricksArtifact
        self.hoyoPlayInstallerURL = hoyoPlayInstallerURL
        self.hoyoPlayPortalURL = hoyoPlayPortalURL
    }

    public static func managedWrapperURL(
        wrapperName: String = defaultConfiguration.wrapperName,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        homeDirectory
            .appendingPathComponent("Applications", isDirectory: true)
            .appendingPathComponent("PetitMac", isDirectory: true)
            .appendingPathComponent(wrapperName, isDirectory: true)
    }

    public static func applicationSupportURL(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("PetitMac", isDirectory: true)
    }

    public static func runtimeDirectoryURL(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        applicationSupportURL(homeDirectory: homeDirectory)
            .appendingPathComponent("Runtime", isDirectory: true)
    }

    public static func winePrefixURL(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        applicationSupportURL(homeDirectory: homeDirectory)
            .appendingPathComponent("Prefix", isDirectory: true)
    }

    public static func hoYoPlayCacheDirectoryURL(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        applicationSupportURL(homeDirectory: homeDirectory)
            .appendingPathComponent("Cache", isDirectory: true)
            .appendingPathComponent("HoYoPlay", isDirectory: true)
    }

    public static func defaultGameInstallURL(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        homeDirectory
            .appendingPathComponent("Games", isDirectory: true)
            .appendingPathComponent("Petit Planet", isDirectory: true)
    }

    public static func cacheDirectoryURL(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        applicationSupportURL(homeDirectory: homeDirectory)
            .appendingPathComponent("Downloads", isDirectory: true)
    }
}

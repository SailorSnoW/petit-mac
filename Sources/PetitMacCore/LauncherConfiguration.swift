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

public enum LauncherConfiguration {
    public static let pinnedTemplate = UpstreamArtifact(
        name: "Template-1.0.30.tar.xz",
        version: "1.0.30",
        url: URL(
            string:
                "https://github.com/Sikarugir-App/Template/releases/download/v1.0/Template-1.0.30.tar.xz"
        )!,
        expectedByteCount: 93_918_968,
        sha256: "addfb59e7eebf19a8a5cd119f968c73c6ab81ef0b3f6b47d4ebc74383e920eca"
    )

    public static let templateLatestReleaseAPIURL = URL(
        string: "https://api.github.com/repos/Sikarugir-App/Template/releases/latest"
    )!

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

    public static func abbreviatePath(
        _ path: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> String {
        let home = homeDirectory.path
        if path == home {
            return "~"
        }
        if path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}

import Foundation

public enum GameLaunchError: LocalizedError, Equatable {
    case gameNotInstalled(URL)
    case runtimeNotReady
    case steamShimUnavailable

    public var errorDescription: String? {
        switch self {
        case .gameNotInstalled(let url):
            "PetitPlanet.exe was not found at \(url.path)."
        case .runtimeNotReady:
            "Wine 11 + DXMT runtime is not set up yet. Click \"Set Up Runtime\" first."
        case .steamShimUnavailable:
            "Compatibility shim is enabled but not installed. Re-run Runtime Setup or disable compatibility mode."
        }
    }
}

public struct GameLaunchPlan: Equatable, Sendable {
    public let executableURL: URL
    public let arguments: [String]
    public let environment: [String: String]
    public let currentDirectoryURL: URL
    public let hiddenRelativePaths: [String]

    public init(
        executableURL: URL,
        arguments: [String],
        environment: [String: String],
        currentDirectoryURL: URL,
        hiddenRelativePaths: [String]
    ) {
        self.executableURL = executableURL
        self.arguments = arguments
        self.environment = environment
        self.currentDirectoryURL = currentDirectoryURL
        self.hiddenRelativePaths = hiddenRelativePaths
    }
}

public struct GameLauncher: Sendable {
    private static let hiddenSuffix = ".petitmac-hidden"
    public static let petitPlanetHiddenVulkanFiles = [
        "PetitPlanet_Data/Plugins/x86_64/vulkan-1.dll",
        "PetitPlanet_Data/Plugins/x86/vulkan-1.dll",
    ]

    private let runner: any CommandRunning

    public init(runner: any CommandRunning = ProcessCommandRunner()) {
        self.runner = runner
    }

    public static func windowsPath(for url: URL) -> String {
        "Z:" + url.standardizedFileURL.path.replacingOccurrences(of: "/", with: "\\")
    }

    public static func buildLaunchPlan(
        installDirectory: URL,
        runtime: RuntimeInspection,
        preferences: LauncherPreferences
    ) throws -> GameLaunchPlan {
        let gameExecutable = installDirectory.appendingPathComponent("PetitPlanet.exe")
        guard FileManager.default.fileExists(atPath: gameExecutable.path) else {
            throw GameLaunchError.gameNotInstalled(gameExecutable)
        }
        guard let wineBinary = runtime.wineBinaryURL, runtime.isPrefixInitialized else {
            throw GameLaunchError.runtimeNotReady
        }

        var environment: [String: String] = [
            "WINEPREFIX": runtime.prefixURL.path,
            "WINEDEBUG": "-all",
            "GST_PLUGIN_FEATURE_RANK": "atdec:MAX,avdec_h264:MAX",
        ]

        if let wineserver = runtime.wineserverURL {
            environment["WINESERVER"] = wineserver.path
        }

        if preferences.enableMSync {
            environment["WINEMSYNC"] = "1"
        } else {
            environment["WINEESYNC"] = "1"
        }

        if preferences.enableMetalHUD {
            environment["MTL_HUD_ENABLED"] = "1"
        }

        if preferences.frameRateLimit != .unlimited {
            environment["DXMT_CONFIG"] =
                "d3d11.preferredMaxFrameRate=\(preferences.frameRateLimit.rawValue)"
        }

        var arguments: [String] = []
        let hiddenFiles: [String]

        if preferences.enableCompatibilityLayer {
            guard let steamShim = runtime.steamShimURL else {
                throw GameLaunchError.steamShimUnavailable
            }
            arguments.append(windowsPath(for: steamShim))
            arguments.append(windowsPath(for: gameExecutable))
            hiddenFiles = Self.petitPlanetHiddenVulkanFiles
        } else {
            arguments.append(windowsPath(for: gameExecutable))
            hiddenFiles = []
        }

        return GameLaunchPlan(
            executableURL: wineBinary,
            arguments: arguments,
            environment: environment,
            currentDirectoryURL: installDirectory,
            hiddenRelativePaths: hiddenFiles
        )
    }

    public func launch(
        installDirectory: URL,
        runtime: RuntimeInspection,
        preferences: LauncherPreferences,
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) async throws -> TimeInterval {
        let plan = try Self.buildLaunchPlan(
            installDirectory: installDirectory,
            runtime: runtime,
            preferences: preferences
        )

        do {
            try WineRegistryManager.applyPrefixSettings(
                enableRetinaMode: preferences.enableRetinaMode,
                windowsVersion: "win11",
                toPrefix: runtime.prefixURL
            )
        } catch {
            onLog(
                .warning,
                "Could not update Wine prefix display settings: \(error.localizedDescription)"
            )
        }

        // Recover any files hidden by a previously interrupted launch before starting.
        restoreHiddenFiles(in: installDirectory, relativePaths: Self.petitPlanetHiddenVulkanFiles)

        if preferences.enableCompatibilityLayer {
            copyHoYoKProtectIfPresent(from: installDirectory, toPrefix: runtime.prefixURL)
            hideFiles(
                in: installDirectory,
                relativePaths: plan.hiddenRelativePaths,
                onLog: onLog
            )
        }

        defer {
            restoreHiddenFiles(
                in: installDirectory,
                relativePaths: Self.petitPlanetHiddenVulkanFiles
            )
        }

        let modeDescription =
            preferences.enableCompatibilityLayer
            ? "DXMT · \(preferences.enableMSync ? "MSync" : "ESync") · Compat"
            : "DXMT · \(preferences.enableMSync ? "MSync" : "ESync")"
        onLog(.command, "Launching PetitPlanet.exe (\(modeDescription))")

        let startedAt = Date()
        let result = try await runner.run(
            executableURL: plan.executableURL,
            arguments: plan.arguments,
            currentDirectoryURL: plan.currentDirectoryURL,
            environment: plan.environment
        ) { line in
            onLog(.info, line)
        }
        let elapsed = max(Date().timeIntervalSince(startedAt), 0)

        if result.exitCode != 0 {
            throw CommandError.nonZeroExit(
                executable: "PetitPlanet.exe",
                exitCode: result.exitCode,
                tailOutput: result.tailOutput()
            )
        }

        return elapsed
    }

    public func stop(
        runtime: RuntimeInspection,
        installDirectory: URL,
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) async {
        defer {
            restoreHiddenFiles(
                in: installDirectory,
                relativePaths: Self.petitPlanetHiddenVulkanFiles
            )
        }
        guard let wineserver = runtime.wineserverURL else { return }
        onLog(.command, "wineserver -k")
        _ = try? await runner.run(
            executableURL: wineserver,
            arguments: ["-k"],
            currentDirectoryURL: runtime.prefixURL,
            environment: ["WINEPREFIX": runtime.prefixURL.path]
        ) { line in
            onLog(.info, line)
        }
    }

    public func recoverInterruptedSession(in installDirectory: URL) {
        restoreHiddenFiles(in: installDirectory, relativePaths: Self.petitPlanetHiddenVulkanFiles)
    }

    private func hideFiles(
        in installDirectory: URL,
        relativePaths: [String],
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) {
        let fileManager = FileManager.default
        for relative in relativePaths {
            let original = installDirectory.appendingPathComponent(relative)
            let hidden = URL(fileURLWithPath: original.path + Self.hiddenSuffix)
            guard fileManager.fileExists(atPath: original.path),
                !fileManager.fileExists(atPath: hidden.path)
            else {
                continue
            }
            do {
                try fileManager.moveItem(at: original, to: hidden)
                onLog(.info, "Temporarily hid \(relative) for login WebView compatibility.")
            } catch {
                onLog(.warning, "Could not hide \(relative): \(error.localizedDescription)")
            }
        }
    }

    private func restoreHiddenFiles(in installDirectory: URL, relativePaths: [String]) {
        let fileManager = FileManager.default
        for relative in relativePaths {
            let original = installDirectory.appendingPathComponent(relative)
            let hidden = URL(fileURLWithPath: original.path + Self.hiddenSuffix)
            guard fileManager.fileExists(atPath: hidden.path) else { continue }
            if !fileManager.fileExists(atPath: original.path) {
                try? fileManager.moveItem(at: hidden, to: original)
            } else {
                try? fileManager.removeItem(at: hidden)
            }
        }
    }

    private func copyHoYoKProtectIfPresent(from installDirectory: URL, toPrefix prefixURL: URL) {
        let fileManager = FileManager.default
        let source = installDirectory.appendingPathComponent("HoYoKProtect.sys")
        guard fileManager.fileExists(atPath: source.path) else { return }
        let system32 = prefixURL.appendingPathComponent(
            "drive_c/windows/system32",
            isDirectory: true
        )
        let destination = system32.appendingPathComponent("HoYoKProtect.sys")
        try? fileManager.createDirectory(at: system32, withIntermediateDirectories: true)
        if fileManager.fileExists(atPath: destination.path) {
            try? fileManager.removeItem(at: destination)
        }
        try? fileManager.copyItem(at: source, to: destination)
    }
}

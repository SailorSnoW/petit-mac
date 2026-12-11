import Foundation
import Testing

@testable import PetitMacCore

private final class RecordingCommandRunner: CommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    var recordedInvocations: [(URL, [String], [String: String]?)] = []
    var onRunHook: (@Sendable (URL, [String], [String: String]?) throws -> Void)?
    var exitCode: Int32 = 0

    func run(
        executableURL: URL,
        arguments: [String],
        currentDirectoryURL: URL?,
        environment: [String: String]?,
        onOutputLine: (@Sendable (String) -> Void)?
    ) async throws -> CommandResult {
        lock.withLock {
            recordedInvocations.append((executableURL, arguments, environment))
        }
        try onRunHook?(executableURL, arguments, environment)
        return CommandResult(exitCode: exitCode, output: "")
    }
}

private struct StubArtifactDownloader: ArtifactDownloading {
    var failWithStatusCodeForNames: [String: Int] = [:]

    func download(
        artifact: UpstreamArtifact,
        to destinationURL: URL,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws -> URL {
        if let statusCode = failWithStatusCodeForNames[artifact.name] {
            throw DownloadError.invalidHTTPResponse(statusCode: statusCode)
        }
        try FileManager.default.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("archive-\(artifact.name)".utf8).write(to: destinationURL)
        onProgress(
            DownloadProgress(
                bytesReceived: artifact.expectedByteCount,
                totalBytes: artifact.expectedByteCount,
                bytesPerSecond: 1_000_000
            )
        )
        return destinationURL
    }
}

private struct StubTemplateArtifactResolver: TemplateArtifactResolving {
    let result: Result<UpstreamArtifact, Error>

    func resolveLatestTemplate(minimumVersion: String) async throws -> UpstreamArtifact {
        try result.get()
    }
}

@Suite("Direct Game Launcher & Runtime")
struct GameLauncherAndRuntimeTests {
    @Test("Builds Wine DXMT launch plan with frame limit, Metal HUD, and compatibility shim")
    func buildLaunchPlanConfiguration() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-launch-plan-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let gameExe = tempDir.appendingPathComponent("PetitPlanet.exe")
        try Data([0x4D, 0x5A]).write(to: gameExe)

        let wineBin = tempDir.appendingPathComponent("wine")
        let wineserver = tempDir.appendingPathComponent("wineserver")
        let frameworksDir = tempDir.appendingPathComponent("Frameworks", isDirectory: true)
        let dxmtWineDir = tempDir.appendingPathComponent("dxmt/wine", isDirectory: true)
        let shimExe = tempDir.appendingPathComponent("steam64.exe")
        let prefixURL = tempDir.appendingPathComponent("prefix", isDirectory: true)

        let runtime = RuntimeInspection(
            runtimeRoot: tempDir,
            prefixURL: prefixURL,
            wineBundleURL: tempDir,
            wineBinaryURL: wineBin,
            wineserverURL: wineserver,
            frameworksURL: frameworksDir,
            dxmtWineURL: dxmtWineDir,
            wineVersion: "WS12WineSikarugir11.0_1",
            dxmtVersion: "v0.80",
            isPrefixInitialized: true,
            steamShimURL: shimExe
        )

        let prefs = LauncherPreferences(
            enableMetalHUD: true,
            enableMSync: true,
            enableRetinaMode: true,
            frameRateLimit: .fps60,
            enableCompatibilityLayer: true
        )

        let plan = try GameLauncher.buildLaunchPlan(
            installDirectory: tempDir,
            runtime: runtime,
            preferences: prefs
        )

        #expect(plan.executableURL == wineBin)
        #expect(plan.arguments.count == 2)
        #expect(plan.arguments[0] == GameLauncher.steamShimWindowsPath)
        #expect(plan.arguments[1].hasSuffix("PetitPlanet.exe"))
        #expect(plan.environment["WINEMSYNC"] == "1")
        #expect(plan.environment["SikarugirAppWine11"] == "1")
        #expect(plan.environment["MTL_HUD_ENABLED"] == "1")
        #expect(plan.environment["DXMT_CONFIG"] == "d3d11.preferredMaxFrameRate=60")
        #expect(plan.environment["WINEDLLPATH_DXMT"] == dxmtWineDir.path)
        #expect(plan.environment["WINEDLLPATH_PREPEND"] == dxmtWineDir.path)
        #expect(
            plan.environment["DYLD_FALLBACK_LIBRARY_PATH"]?.contains(frameworksDir.path) == true
        )
        #expect(
            plan.environment["DYLD_FALLBACK_LIBRARY_PATH"]?.contains(
                "GStreamer.framework/Libraries"
            ) == true
        )
        #expect(
            plan.environment["GST_PLUGIN_PATH"]
                == frameworksDir.appendingPathComponent(
                    "GStreamer.framework/Libraries/gstreamer-1.0"
                ).path
        )
        #expect(plan.hiddenRelativePaths == GameLauncher.petitPlanetHiddenVulkanFiles)

        let runtimeWithoutLibraries = RuntimeInspection(
            runtimeRoot: tempDir,
            prefixURL: prefixURL,
            wineBundleURL: tempDir,
            wineBinaryURL: wineBin,
            wineserverURL: wineserver,
            frameworksURL: nil,
            dxmtWineURL: nil,
            wineVersion: "WS12WineSikarugir11.0_1",
            isPrefixInitialized: true,
            steamShimURL: shimExe
        )
        #expect(!runtimeWithoutLibraries.isReadyForDirectLaunch)
        #expect(throws: GameLaunchError.runtimeNotReady) {
            _ = try GameLauncher.buildLaunchPlan(
                installDirectory: tempDir,
                runtime: runtimeWithoutLibraries,
                preferences: prefs
            )
        }

        let runtimeWithoutShim = RuntimeInspection(
            runtimeRoot: tempDir,
            prefixURL: prefixURL,
            wineBundleURL: tempDir,
            wineBinaryURL: wineBin,
            wineserverURL: wineserver,
            frameworksURL: frameworksDir,
            dxmtWineURL: dxmtWineDir,
            wineVersion: "WS12WineSikarugir11.0_1",
            isPrefixInitialized: true,
            steamShimURL: nil
        )
        #expect(throws: GameLaunchError.steamShimUnavailable) {
            _ = try GameLauncher.buildLaunchPlan(
                installDirectory: tempDir,
                runtime: runtimeWithoutShim,
                preferences: prefs
            )
        }
    }

    @Test("Temporarily hides vulkan-1.dll during launch and restores it on exit")
    func hidesAndRestoresVulkanLoader() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-vulkan-hide-\(UUID().uuidString)",
            isDirectory: true
        )
        let pluginsDir = tempDir.appendingPathComponent(
            "PetitPlanet_Data/Plugins/x86_64",
            isDirectory: true
        )
        let prefixDir = tempDir.appendingPathComponent("Prefix", isDirectory: true)
        try FileManager.default.createDirectory(at: pluginsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: prefixDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try Data([0x4D, 0x5A]).write(to: tempDir.appendingPathComponent("PetitPlanet.exe"))
        let steam64URL = tempDir.appendingPathComponent("steam64.exe")
        let steam32URL = tempDir.appendingPathComponent("steam32.exe")
        try Data("MZ64".utf8).write(to: steam64URL)
        try Data("MZ32".utf8).write(to: steam32URL)
        let vulkanDLL = pluginsDir.appendingPathComponent("vulkan-1.dll")
        try Data("vulkan".utf8).write(to: vulkanDLL)
        try Data("driver".utf8).write(to: tempDir.appendingPathComponent("HoYoKProtect.sys"))

        let runner = RecordingCommandRunner()
        let lock = NSLock()
        nonisolated(unsafe) var wasHiddenDuringLaunch = false
        runner.onRunHook = { _, _, _ in
            let exists = FileManager.default.fileExists(atPath: vulkanDLL.path)
            lock.withLock {
                wasHiddenDuringLaunch = !exists
            }
        }

        let runtime = RuntimeInspection(
            runtimeRoot: tempDir,
            prefixURL: prefixDir,
            wineBundleURL: tempDir,
            wineBinaryURL: tempDir.appendingPathComponent("wine"),
            wineserverURL: tempDir.appendingPathComponent("wineserver"),
            frameworksURL: tempDir.appendingPathComponent("Frameworks", isDirectory: true),
            dxmtWineURL: tempDir.appendingPathComponent("dxmt/wine", isDirectory: true),
            wineVersion: "11.0_1",
            isPrefixInitialized: true,
            steamShimURL: steam64URL
        )

        let launcher = GameLauncher(runner: runner)
        _ = try await launcher.launch(
            installDirectory: tempDir,
            runtime: runtime,
            preferences: LauncherPreferences(enableCompatibilityLayer: true),
            onLog: { _, _ in }
        )

        #expect(wasHiddenDuringLaunch)
        #expect(FileManager.default.fileExists(atPath: vulkanDLL.path))
        let system32Steam = prefixDir.appendingPathComponent("drive_c/windows/system32/steam.exe")
        let syswow64Steam = prefixDir.appendingPathComponent("drive_c/windows/syswow64/steam.exe")
        #expect(
            FileManager.default.contentsEqual(atPath: steam64URL.path, andPath: system32Steam.path))
        #expect(
            FileManager.default.contentsEqual(atPath: steam32URL.path, andPath: syswow64Steam.path))
        let copiedSys = prefixDir.appendingPathComponent(
            "drive_c/windows/system32/HoYoKProtect.sys"
        )
        #expect(FileManager.default.fileExists(atPath: copiedSys.path))

        _ = try await launcher.launch(
            installDirectory: tempDir,
            runtime: runtime,
            preferences: LauncherPreferences(enableCompatibilityLayer: false),
            onLog: { _, _ in }
        )
        #expect(!FileManager.default.fileExists(atPath: system32Steam.path))
        #expect(!FileManager.default.fileExists(atPath: syswow64Steam.path))

        await launcher.stop(
            runtime: runtime,
            installDirectory: tempDir,
            onLog: { _, _ in }
        )
        let stopInvocation = runner.recordedInvocations.last
        #expect(stopInvocation?.0.lastPathComponent == "wineserver")
        #expect(stopInvocation?.1 == ["-k"])
        #expect(stopInvocation?.2?["SikarugirAppWine11"] == "1")
        #expect(
            stopInvocation?.2?["DYLD_FALLBACK_LIBRARY_PATH"]?.contains(
                tempDir.appendingPathComponent("Frameworks").path
            ) == true
        )
    }

    @Test("Persists GameInstallRecord and LauncherPreferences cleanly")
    func stateStorePersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-state-store-\(UUID().uuidString)",
            isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = GameStateStore(baseDirectory: tempDir)
        let record = GameInstallRecord(
            installDirectoryPath: "/Users/test/Games/Petit Planet",
            installedVersion: "1.0.0",
            installedBuildID: "build-abc",
            selectedVoices: [.english, .japanese],
            status: .installed,
            totalPlaySeconds: 5400,
            lastPlayedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        try store.saveRecord(record)
        let loadedRecord = store.loadRecord()
        #expect(loadedRecord == record)
        #expect(loadedRecord.formattedPlayTime == "1 hr 30 min")

        let prefs = LauncherPreferences(
            enableMetalHUD: true,
            enableMSync: false,
            enableRetinaMode: false,
            frameRateLimit: .fps90,
            enableCompatibilityLayer: true
        )
        try store.savePreferences(prefs)
        #expect(store.loadPreferences() == prefs)
    }

    @Test("Applies Retina and Windows 11 settings directly to standalone Wine prefix")
    func prefixRegistrySettings() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-prefix-reg-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let userReg = tempDir.appendingPathComponent("user.reg")
        try "WINE REGISTRY Version 2\n".write(to: userReg, atomically: true, encoding: .utf8)

        try WineRegistryManager.applyPrefixSettings(
            enableRetinaMode: true,
            windowsVersion: "win11",
            toPrefix: tempDir
        )
        #expect(WineRegistryManager.readRetinaMode(prefixURL: tempDir) == true)
        let content = try String(contentsOf: userReg, encoding: .utf8)
        #expect(content.contains("\"Version\"=\"win11\""))
    }

    @Test("Installs Wine runtime, Proton shim, and initializes isolated Windows 11 prefix")
    func runtimeManagerInstallsAndInspects() async throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-runtime-mgr-\(UUID().uuidString)",
            isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let runtimeRoot = tempRoot.appendingPathComponent("Runtime", isDirectory: true)
        let prefixURL = tempRoot.appendingPathComponent("Prefix", isDirectory: true)
        let cacheDir = tempRoot.appendingPathComponent("Cache", isDirectory: true)

        let runner = RecordingCommandRunner()
        runner.onRunHook = { executable, arguments, _ in
            let fm = FileManager.default
            if executable.lastPathComponent == "tar",
                let destIndex = arguments.firstIndex(of: "-C"),
                destIndex + 1 < arguments.count
            {
                let dest = URL(fileURLWithPath: arguments[destIndex + 1])
                if arguments.contains(where: { $0.contains("Contents/Frameworks") }) {
                    let bundleName = "Template-\(LauncherConfiguration.pinnedTemplate.version).app"
                    let frameworksDir = dest.appendingPathComponent(
                        "\(bundleName)/Contents/Frameworks/GStreamer.framework/Libraries/gstreamer-1.0",
                        isDirectory: true
                    )
                    try fm.createDirectory(at: frameworksDir, withIntermediateDirectories: true)
                    let libinotify = dest.appendingPathComponent(
                        "\(bundleName)/Contents/Frameworks/libinotify.0.dylib"
                    )
                    try Data("dylib".utf8).write(to: libinotify)

                    let dxmtUnixDir = dest.appendingPathComponent(
                        "\(bundleName)/Contents/SharedSupport/renderer/dxmt/wine/x86_64-unix",
                        isDirectory: true
                    )
                    try fm.createDirectory(at: dxmtUnixDir, withIntermediateDirectories: true)
                    try Data("winemetal".utf8).write(
                        to: dxmtUnixDir.appendingPathComponent("winemetal.so")
                    )
                    try Data("v0.80\n".utf8).write(
                        to: dest.appendingPathComponent(
                            "\(bundleName)/Contents/SharedSupport/renderer/dxmt/version"
                        )
                    )
                } else {
                    let binDir = dest.appendingPathComponent("wswine.bundle/bin", isDirectory: true)
                    try fm.createDirectory(at: binDir, withIntermediateDirectories: true)
                    for name in ["wine", "wineserver"] {
                        let bin = binDir.appendingPathComponent(name)
                        try Data("#!/bin/sh\n".utf8).write(to: bin)
                        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
                    }
                    try Data("WS12WineSikarugir11.0_1\n".utf8).write(
                        to: dest.appendingPathComponent("wswine.bundle/version")
                    )
                }
            } else if executable.lastPathComponent == "ditto", arguments.count >= 3 {
                let dest = URL(fileURLWithPath: arguments[2])
                try fm.createDirectory(at: dest, withIntermediateDirectories: true)
                try Data([0x4D, 0x5A]).write(to: dest.appendingPathComponent("steam64.exe"))
            } else if executable.lastPathComponent == "wine", arguments == ["wineboot", "-u"] {
                try fm.createDirectory(at: prefixURL, withIntermediateDirectories: true)
                try Data("reg".utf8).write(to: prefixURL.appendingPathComponent("system.reg"))
                try "WINE REGISTRY Version 2\n".write(
                    to: prefixURL.appendingPathComponent("user.reg"),
                    atomically: true,
                    encoding: .utf8
                )
            }
        }

        let manager = RuntimeManager(
            runtimeRoot: runtimeRoot,
            prefixURL: prefixURL,
            cacheDirectory: cacheDir,
            downloader: StubArtifactDownloader(),
            runner: runner
        )

        #expect(!manager.inspect().isReadyForDirectLaunch)

        let installed = try await manager.installOrRepairRuntime(
            includeSteamShim: true,
            enableRetinaMode: true,
            onProgress: { _ in },
            onLog: { _, _ in }
        )

        #expect(installed.isWineInstalled)
        #expect(installed.areFrameworksInstalled)
        #expect(installed.isDXMTInstalled)
        #expect(installed.isRuntimeLibrariesInstalled)
        #expect(installed.dxmtVersion == "v0.80")
        #expect(installed.templateVersion == LauncherConfiguration.pinnedTemplate.version)
        #expect(installed.isSteamShimInstalled)
        #expect(installed.steamShimVersion == LauncherConfiguration.pinnedSteamShim.version)
        #expect(installed.isPrefixInitialized)
        #expect(installed.isReadyForDirectLaunch)
        #expect(installed.shortWineLabel == "Wine 11.0")
        #expect(!installed.needsEngineUpgrade(pinnedVersion: "11.0_1"))
        #expect(installed.needsEngineUpgrade(pinnedVersion: "11.0_2"))
        #expect(
            !installed.needsTemplateUpgrade(
                pinnedVersion: LauncherConfiguration.pinnedTemplate.version
            )
        )
        #expect(!installed.needsTemplateUpgrade(pinnedVersion: "1.0.29"))
        #expect(installed.needsTemplateUpgrade(pinnedVersion: "1.0.31"))
        #expect(
            !installed.needsSteamShimUpgrade(
                pinnedVersion: LauncherConfiguration.pinnedSteamShim.version
            )
        )
        #expect(installed.needsSteamShimUpgrade(pinnedVersion: "proton-10.0-5"))
        #expect(WineRegistryManager.readRetinaMode(prefixURL: prefixURL) == true)

        let winebootCall = runner.recordedInvocations.first {
            $0.0.lastPathComponent == "wine" && $0.1 == ["wineboot", "-u"]
        }
        #expect(winebootCall?.2?["SikarugirAppWine11"] == "1")
        #expect(
            winebootCall?.2?["DYLD_FALLBACK_LIBRARY_PATH"]?.contains(
                runtimeRoot.appendingPathComponent("Frameworks").path
            ) == true
        )
        #expect(
            winebootCall?.2?["WINEDLLPATH_DXMT"]
                == runtimeRoot.appendingPathComponent("dxmt/wine").path
        )
        #expect(
            winebootCall?.2?["WINEDLLPATH_PREPEND"]
                == runtimeRoot.appendingPathComponent("dxmt/wine").path
        )

        let wineserverWaitCall = runner.recordedInvocations.first {
            $0.0.lastPathComponent == "wineserver" && $0.1 == ["-w"]
        }
        #expect(wineserverWaitCall?.2?["SikarugirAppWine11"] == "1")
        #expect(
            wineserverWaitCall?.2?["DYLD_FALLBACK_LIBRARY_PATH"]?.contains(
                runtimeRoot.appendingPathComponent("Frameworks").path
            ) == true
        )

        // Upgrading pinned template and shim versions triggers re-extraction and updates markers.
        let bumpedTemplate = UpstreamArtifact(
            name: "Template-1.0.31.tar.xz",
            version: "1.0.31",
            url: LauncherConfiguration.pinnedTemplate.url,
            expectedByteCount: LauncherConfiguration.pinnedTemplate.expectedByteCount,
            sha256: LauncherConfiguration.pinnedTemplate.sha256
        )
        let bumpedShim = UpstreamArtifact(
            name: "steam-shim-proton-10.0-5.zip",
            version: "proton-10.0-5",
            url: LauncherConfiguration.pinnedSteamShim.url,
            expectedByteCount: LauncherConfiguration.pinnedSteamShim.expectedByteCount,
            sha256: LauncherConfiguration.pinnedSteamShim.sha256
        )
        let upgradeRunner = RecordingCommandRunner()
        upgradeRunner.onRunHook = { executable, arguments, _ in
            let fm = FileManager.default
            if executable.lastPathComponent == "tar",
                let destIndex = arguments.firstIndex(of: "-C"),
                destIndex + 1 < arguments.count
            {
                let dest = URL(fileURLWithPath: arguments[destIndex + 1])
                let bundleName = "Template-1.0.31.app"
                let frameworksDir = dest.appendingPathComponent(
                    "\(bundleName)/Contents/Frameworks/GStreamer.framework/Libraries/gstreamer-1.0",
                    isDirectory: true
                )
                try fm.createDirectory(at: frameworksDir, withIntermediateDirectories: true)
                try Data("dylib".utf8).write(
                    to: dest.appendingPathComponent(
                        "\(bundleName)/Contents/Frameworks/libinotify.0.dylib"
                    )
                )
                let dxmtUnixDir = dest.appendingPathComponent(
                    "\(bundleName)/Contents/SharedSupport/renderer/dxmt/wine/x86_64-unix",
                    isDirectory: true
                )
                try fm.createDirectory(at: dxmtUnixDir, withIntermediateDirectories: true)
                try Data("winemetal".utf8).write(
                    to: dxmtUnixDir.appendingPathComponent("winemetal.so")
                )
                try Data("v0.82\n".utf8).write(
                    to: dest.appendingPathComponent(
                        "\(bundleName)/Contents/SharedSupport/renderer/dxmt/version"
                    )
                )
            } else if executable.lastPathComponent == "ditto", arguments.count >= 3 {
                let dest = URL(fileURLWithPath: arguments[2])
                try fm.createDirectory(at: dest, withIntermediateDirectories: true)
                try Data([0x4D, 0x5A]).write(to: dest.appendingPathComponent("steam64.exe"))
            }
        }
        let upgradedManager = RuntimeManager(
            engineArtifact: LauncherConfiguration.pinnedEngine,
            templateArtifact: bumpedTemplate,
            steamShimArtifact: bumpedShim,
            runtimeRoot: runtimeRoot,
            prefixURL: prefixURL,
            cacheDirectory: cacheDir,
            downloader: StubArtifactDownloader(),
            runner: upgradeRunner
        )
        let upgraded = try await upgradedManager.installOrRepairRuntime(
            includeSteamShim: true,
            enableRetinaMode: true,
            onProgress: { _ in },
            onLog: { _, _ in }
        )
        #expect(upgraded.templateVersion == "1.0.31")
        #expect(upgraded.dxmtVersion == "v0.82")
        #expect(upgraded.steamShimVersion == "proton-10.0-5")
        #expect(upgradeRunner.recordedInvocations.contains { $0.0.lastPathComponent == "tar" })
        #expect(upgradeRunner.recordedInvocations.contains { $0.0.lastPathComponent == "ditto" })
    }

    @Test("Falls back to latest verified GitHub Template release when pinned archive returns 404")
    func runtimeManagerFallsBackOnTemplate404() async throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-runtime-404-\(UUID().uuidString)",
            isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let runtimeRoot = tempRoot.appendingPathComponent("Runtime", isDirectory: true)
        let prefixURL = tempRoot.appendingPathComponent("Prefix", isDirectory: true)
        let cacheDir = tempRoot.appendingPathComponent("Cache", isDirectory: true)

        let pinned = UpstreamArtifact(
            name: "Template-1.0.30.tar.xz",
            version: "1.0.30",
            url: URL(
                string:
                    "https://github.com/Sikarugir-App/Template/releases/download/v1.0/Template-1.0.30.tar.xz"
            )!,
            expectedByteCount: 93_918_968,
            sha256: "addfb59e7eebf19a8a5cd119f968c73c6ab81ef0b3f6b47d4ebc74383e920eca"
        )
        let latest = UpstreamArtifact(
            name: "Template-1.0.31.tar.xz",
            version: "1.0.31",
            url: URL(
                string:
                    "https://github.com/Sikarugir-App/Template/releases/download/v1.0/Template-1.0.31.tar.xz"
            )!,
            expectedByteCount: 94_000_000,
            sha256: String(repeating: "a", count: 64)
        )

        let runner = RecordingCommandRunner()
        runner.onRunHook = { executable, arguments, _ in
            let fm = FileManager.default
            if executable.lastPathComponent == "tar",
                let destIndex = arguments.firstIndex(of: "-C"),
                destIndex + 1 < arguments.count
            {
                let dest = URL(fileURLWithPath: arguments[destIndex + 1])
                if arguments.contains(where: { $0.contains("Contents/Frameworks") }) {
                    let bundleName = "Template-1.0.31.app"
                    let frameworksDir = dest.appendingPathComponent(
                        "\(bundleName)/Contents/Frameworks/GStreamer.framework/Libraries/gstreamer-1.0",
                        isDirectory: true
                    )
                    try fm.createDirectory(at: frameworksDir, withIntermediateDirectories: true)
                    try Data("dylib".utf8).write(
                        to: dest.appendingPathComponent(
                            "\(bundleName)/Contents/Frameworks/libinotify.0.dylib"
                        )
                    )
                    let dxmtUnixDir = dest.appendingPathComponent(
                        "\(bundleName)/Contents/SharedSupport/renderer/dxmt/wine/x86_64-unix",
                        isDirectory: true
                    )
                    try fm.createDirectory(at: dxmtUnixDir, withIntermediateDirectories: true)
                    try Data("winemetal".utf8).write(
                        to: dxmtUnixDir.appendingPathComponent("winemetal.so")
                    )
                    try Data("v0.82\n".utf8).write(
                        to: dest.appendingPathComponent(
                            "\(bundleName)/Contents/SharedSupport/renderer/dxmt/version"
                        )
                    )
                } else {
                    let binDir = dest.appendingPathComponent("wswine.bundle/bin", isDirectory: true)
                    try fm.createDirectory(at: binDir, withIntermediateDirectories: true)
                    for name in ["wine", "wineserver"] {
                        let bin = binDir.appendingPathComponent(name)
                        try Data("#!/bin/sh\n".utf8).write(to: bin)
                        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
                    }
                    try Data("WS12WineSikarugir11.0_1\n".utf8).write(
                        to: dest.appendingPathComponent("wswine.bundle/version")
                    )
                }
            } else if executable.lastPathComponent == "wine", arguments == ["wineboot", "-u"] {
                try fm.createDirectory(at: prefixURL, withIntermediateDirectories: true)
                try Data("reg".utf8).write(to: prefixURL.appendingPathComponent("system.reg"))
                try "WINE REGISTRY Version 2\n".write(
                    to: prefixURL.appendingPathComponent("user.reg"),
                    atomically: true,
                    encoding: .utf8
                )
            }
        }

        let manager = RuntimeManager(
            engineArtifact: LauncherConfiguration.pinnedEngine,
            templateArtifact: pinned,
            steamShimArtifact: LauncherConfiguration.pinnedSteamShim,
            runtimeRoot: runtimeRoot,
            prefixURL: prefixURL,
            cacheDirectory: cacheDir,
            downloader: StubArtifactDownloader(failWithStatusCodeForNames: [pinned.name: 404]),
            templateResolver: StubTemplateArtifactResolver(result: .success(latest)),
            runner: runner
        )

        let installed = try await manager.installOrRepairRuntime(
            includeSteamShim: false,
            enableRetinaMode: true,
            onProgress: { _ in },
            onLog: { _, _ in }
        )

        #expect(installed.isRuntimeLibrariesInstalled)
        #expect(installed.templateVersion == "1.0.31")
        #expect(installed.dxmtVersion == "v0.82")
        #expect(!installed.needsTemplateUpgrade(pinnedVersion: pinned.version))

        // Non-404 HTTP errors should propagate directly without invoking fallback resolution.
        let failingTempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-runtime-500-\(UUID().uuidString)",
            isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: failingTempRoot) }
        let non404Manager = RuntimeManager(
            engineArtifact: LauncherConfiguration.pinnedEngine,
            templateArtifact: pinned,
            steamShimArtifact: LauncherConfiguration.pinnedSteamShim,
            runtimeRoot: failingTempRoot.appendingPathComponent("Runtime", isDirectory: true),
            prefixURL: failingTempRoot.appendingPathComponent("Prefix", isDirectory: true),
            cacheDirectory: failingTempRoot.appendingPathComponent("Cache", isDirectory: true),
            downloader: StubArtifactDownloader(failWithStatusCodeForNames: [pinned.name: 500]),
            templateResolver: StubTemplateArtifactResolver(result: .success(latest)),
            runner: runner
        )
        await #expect(throws: DownloadError.invalidHTTPResponse(statusCode: 500)) {
            _ = try await non404Manager.installOrRepairRuntime(
                includeSteamShim: false,
                enableRetinaMode: true,
                onProgress: { _ in },
                onLog: { _, _ in }
            )
        }
    }

    @Test("GitHub template resolver validates SHA-256 digest, trusted URL, and minimum version")
    func gitHubTemplateResolverValidation() async throws {
        let validDigest = "addfb59e7eebf19a8a5cd119f968c73c6ab81ef0b3f6b47d4ebc74383e920eca"
        let json = """
            {
              "assets": [
                {
                  "name": "Template-1.0.29.tar.xz",
                  "size": 95811820,
                  "digest": "sha256:\(String(repeating: "1", count: 64))",
                  "browser_download_url": "https://github.com/Sikarugir-App/Template/releases/download/v1.0/Template-1.0.29.tar.xz"
                },
                {
                  "name": "Template-1.0.32.tar.xz",
                  "size": 94000000,
                  "digest": null,
                  "browser_download_url": "https://github.com/Sikarugir-App/Template/releases/download/v1.0/Template-1.0.32.tar.xz"
                },
                {
                  "name": "Template-1.0.33.tar.xz",
                  "size": 94000000,
                  "digest": "sha256:\(String(repeating: "2", count: 64))",
                  "browser_download_url": "https://evil.example.com/Sikarugir-App/Template/releases/download/v1.0/Template-1.0.33.tar.xz"
                },
                {
                  "name": "Template-1.0.30.tar.xz",
                  "size": 93918968,
                  "digest": "sha256:\(validDigest)",
                  "browser_download_url": "https://github.com/Sikarugir-App/Template/releases/download/v1.0/Template-1.0.30.tar.xz"
                }
              ]
            }
            """

        let resolved = try GitHubTemplateArtifactResolver.parseLatestTemplate(
            from: Data(json.utf8),
            minimumVersion: "1.0.30"
        )
        #expect(resolved.name == "Template-1.0.30.tar.xz")
        #expect(resolved.version == "1.0.30")
        #expect(resolved.expectedByteCount == 93_918_968)
        #expect(resolved.sha256 == validDigest)

        #expect(throws: TemplateResolutionError.noVerifiedTemplateAsset) {
            _ = try GitHubTemplateArtifactResolver.parseLatestTemplate(
                from: Data(json.utf8),
                minimumVersion: "1.0.31"
            )
        }

        let failingResolver = GitHubTemplateArtifactResolver { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 403,
                httpVersion: nil,
                headerFields: nil
            )!
            return (Data(), response)
        }
        await #expect(throws: TemplateResolutionError.invalidHTTPResponse(statusCode: 403)) {
            _ = try await failingResolver.resolveLatestTemplate(minimumVersion: "1.0.30")
        }
    }
}

import Foundation
import Testing

@testable import PetitMacCore

private final class RecordingCommandRunner: CommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    var recordedInvocations: [(URL, [String], [String: String]?)] = []
    var onRunHook: (@Sendable () -> Void)?
    var exitCode: Int32 = 0

    func run(
        executableURL: URL,
        arguments: [String],
        currentDirectoryURL: URL?,
        onOutputLine: (@Sendable (String) -> Void)?
    ) async throws -> CommandResult {
        try await run(
            executableURL: executableURL,
            arguments: arguments,
            currentDirectoryURL: currentDirectoryURL,
            environment: nil,
            onOutputLine: onOutputLine
        )
    }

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
        onRunHook?()
        return CommandResult(exitCode: exitCode, output: "")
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
        let shimExe = tempDir.appendingPathComponent("steam64.exe")
        let prefixURL = tempDir.appendingPathComponent("prefix", isDirectory: true)

        let runtime = RuntimeInspection(
            runtimeRoot: tempDir,
            prefixURL: prefixURL,
            wineBundleURL: tempDir,
            wineBinaryURL: wineBin,
            wineserverURL: wineserver,
            wineVersion: "WS12WineSikarugir11.0_1",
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
        #expect(plan.arguments[0].hasSuffix("steam64.exe"))
        #expect(plan.arguments[1].hasSuffix("PetitPlanet.exe"))
        #expect(plan.environment["WINEMSYNC"] == "1")
        #expect(plan.environment["MTL_HUD_ENABLED"] == "1")
        #expect(plan.environment["DXMT_CONFIG"] == "d3d11.preferredMaxFrameRate=60")
        #expect(plan.hiddenRelativePaths == GameLauncher.petitPlanetHiddenVulkanFiles)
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
        let vulkanDLL = pluginsDir.appendingPathComponent("vulkan-1.dll")
        try Data("vulkan".utf8).write(to: vulkanDLL)
        try Data("driver".utf8).write(to: tempDir.appendingPathComponent("HoYoKProtect.sys"))

        let runner = RecordingCommandRunner()
        let lock = NSLock()
        nonisolated(unsafe) var wasHiddenDuringLaunch = false
        runner.onRunHook = {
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
            wineVersion: "11.0_1",
            isPrefixInitialized: true,
            steamShimURL: tempDir.appendingPathComponent("steam64.exe")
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
        let copiedSys = prefixDir.appendingPathComponent(
            "drive_c/windows/system32/HoYoKProtect.sys"
        )
        #expect(FileManager.default.fileExists(atPath: copiedSys.path))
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
}

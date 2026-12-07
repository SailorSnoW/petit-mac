import Foundation
import PetitMacCore
import Testing

@Suite("Launcher Models")
struct LauncherModelsTests {
    @Test("DownloadProgress computes clamped fraction and speed summary")
    func downloadProgressComputesClampedFraction() {
        let progress = DownloadProgress(
            bytesReceived: 50_000_000,
            totalBytes: 100_000_000,
            bytesPerSecond: 10_000_000
        )

        #expect(abs(progress.fractionCompleted - 0.5) < 0.001)
        #expect(progress.formattedSummary.contains("/s"))

        let clamped = DownloadProgress(bytesReceived: 200, totalBytes: 100, bytesPerSecond: 0)
        #expect(clamped.fractionCompleted == 1.0)
    }

    @Test("WineVersionParser ignores WS prefix and compares version tuples")
    func wineVersionParserComparison() {
        #expect(WineVersionParser.versionNumbers(in: "WS12WineSikarugir11.0_1") == [11, 0, 1])
        #expect(WineVersionParser.shortLabel(for: "WS12WineSikarugir11.0_1") == "Wine 11.0")
        #expect(
            WineVersionParser.shortLabel(for: "wine sikarugir 11.0 (revision 1)") == "Wine 11.0")
        #expect(WineVersionParser.shortLabel(for: "") == "Wine 11")

        #expect(!WineVersionParser.isVersion("WS12WineSikarugir11.0_1", olderThan: "11.0_1"))
        #expect(WineVersionParser.isVersion("WS12WineSikarugir11.0_1", olderThan: "11.0_2"))
        #expect(WineVersionParser.isVersion("wine sikarugir 11.0 (revision 1)", olderThan: "11.1"))
    }

    @Test("AppVersion formats bundle metadata and dev fallback")
    func appVersionFormatsBundleMetadataAndDevFallback() {
        let release = AppVersion(infoDictionary: [
            "CFBundleShortVersionString": "0.2.0",
            "CFBundleVersion": "42",
        ])
        #expect(release.displayLabel == "v0.2.0")
        #expect(release.detailedLabel == "v0.2.0 (42)")

        let prefixed = AppVersion(shortVersion: "v0.2.0-beta.1", buildNumber: nil)
        #expect(prefixed.displayLabel == "v0.2.0-beta.1")
        #expect(prefixed.detailedLabel == "v0.2.0-beta.1")

        let unbundled = AppVersion(infoDictionary: nil)
        #expect(unbundled.displayLabel == "dev")
        #expect(unbundled.detailedLabel == "dev")

        let empty = AppVersion(shortVersion: "  ", buildNumber: "1")
        #expect(empty.displayLabel == "dev")
        #expect(empty.detailedLabel == "dev")
    }

    @Test("LogEntry formats timestamp as HH:MM:SS")
    func logEntryFormatsTimestampAsHHMMSS() {
        let entry = LogEntry(level: .info, message: "Hello")
        #expect(entry.formattedTimestamp.count == 8)
        #expect(entry.formattedTimestamp.split(separator: ":").count == 3)
    }

    @Test("StorageInspector measures package bundles such as wswine.bundle accurately")
    func storageInspectorMeasuresPackageBundles() throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-storage-\(UUID().uuidString)",
            isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let runtimeDir = tempRoot.appendingPathComponent("Runtime", isDirectory: true)
        let bundleBinDir = runtimeDir.appendingPathComponent("wswine.bundle/bin", isDirectory: true)
        let prefixDir = tempRoot.appendingPathComponent("Prefix", isDirectory: true)
        let gameDir = tempRoot.appendingPathComponent("Game", isDirectory: true)
        let cacheDir = tempRoot.appendingPathComponent("Cache", isDirectory: true)

        for dir in [bundleBinDir, prefixDir, gameDir, cacheDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let winePayload = Data(repeating: 0xAA, count: 4096)
        let prefixPayload = Data(repeating: 0xBB, count: 1024)
        let gamePayload = Data(repeating: 0xCC, count: 2048)
        let cachePayload = Data(repeating: 0xDD, count: 512)

        try winePayload.write(to: bundleBinDir.appendingPathComponent("wine"))
        try prefixPayload.write(to: prefixDir.appendingPathComponent("system.reg"))
        try gamePayload.write(to: gameDir.appendingPathComponent("PetitPlanet.exe"))
        try cachePayload.write(to: cacheDir.appendingPathComponent("bg.webp"))

        let summary = StorageInspector.inspect(
            gameDirectory: gameDir,
            runtimeDirectory: runtimeDir,
            prefixDirectory: prefixDir,
            cacheDirectories: [cacheDir]
        )

        #expect(summary.runtimeBytes == 5120)
        #expect(summary.gameBytes == 2048)
        #expect(summary.cacheBytes == 512)
        #expect(summary.totalManagedBytes == 7680)
        #expect(summary.volumeFreeBytes > 0)
    }
}

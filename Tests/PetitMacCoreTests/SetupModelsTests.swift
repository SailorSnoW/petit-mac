import Foundation
import PetitMacCore
import Testing

@Test
func overallProgressAveragesStepStatesSmoothly() {
    let steps: [SetupStepState] = [
        SetupStepState(id: .systemCheck, status: .completed(detail: "OK")),
        SetupStepState(id: .downloadTemplate, status: .inProgress(progress: 0.5, detail: "50%")),
        SetupStepState(id: .downloadEngine, status: .pending),
        SetupStepState(id: .assembleWrapper, status: .pending),
    ]

    let overall = SetupStepState.computeOverallProgress(for: steps)
    #expect(abs(overall - 0.375) < 0.001)
}

@Test
func downloadProgressComputesClampedFraction() {
    let progress = DownloadProgress(
        bytesReceived: 50_000_000,
        totalBytes: 100_000_000,
        bytesPerSecond: 10_000_000
    )

    #expect(abs(progress.fractionCompleted - 0.5) < 0.001)
    #expect(progress.formattedSummary.contains("/s"))
}

@Test
func wrapperInspectionDetectsPinnedEngineUpgradeLocally() {
    let inspection = WrapperInspection(
        wrapperURL: URL(fileURLWithPath: "/tmp/PetitPlanet.app"),
        exists: true,
        wineVersion: "wine sikarugir 11.0 (revision 1)",
        hasPrefix: true,
        hasVCRuntime: true,
        hasHoYoPlay: true,
        settings: nil
    )

    #expect(!inspection.needsPinnedEngineUpgrade(pinnedVersion: "11.0_1"))
    #expect(inspection.needsPinnedEngineUpgrade(pinnedVersion: "11.0_2"))
    #expect(inspection.needsPinnedEngineUpgrade(pinnedVersion: "11.1"))
}

@Test
func wineVersionParserIgnoresWSPrefix() {
    #expect(WineVersionParser.versionNumbers(in: "WS12WineSikarugir11.0_1") == [11, 0, 1])
    #expect(WineVersionParser.shortLabel(for: "WS12WineSikarugir11.0_1") == "Wine 11.0")
    #expect(WineVersionParser.shortLabel(for: "wine sikarugir 11.0 (revision 1)") == "Wine 11.0")

    let wsPrefixedInspection = WrapperInspection(
        wrapperURL: URL(fileURLWithPath: "/tmp/PetitPlanet.app"),
        exists: true,
        wineVersion: "WS12WineSikarugir11.0_1",
        hasPrefix: true,
        hasVCRuntime: true,
        hasHoYoPlay: true,
        settings: nil
    )
    #expect(!wsPrefixedInspection.needsPinnedEngineUpgrade(pinnedVersion: "11.0_1"))
    #expect(wsPrefixedInspection.needsPinnedEngineUpgrade(pinnedVersion: "11.0_2"))
}

@Test
func executableValidatorChecksMZMagicHeader() throws {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
        "petitmac-exe-\(UUID().uuidString)",
        isDirectory: true
    )
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let validExe = tempDir.appendingPathComponent("valid.exe")
    try Data([0x4D, 0x5A, 0x90, 0x00]).write(to: validExe)
    #expect(ExecutableValidator.isValidWindowsExecutable(at: validExe))

    let invalidFile = tempDir.appendingPathComponent("invalid.exe")
    try Data("<html>not an exe</html>".utf8).write(to: invalidFile)
    #expect(!ExecutableValidator.isValidWindowsExecutable(at: invalidFile))
}

@Test
func appVersionFormatsBundleMetadataAndDevFallback() {
    let release = AppVersion(infoDictionary: [
        "CFBundleShortVersionString": "0.1.0",
        "CFBundleVersion": "42",
    ])
    #expect(release.displayLabel == "v0.1.0")
    #expect(release.detailedLabel == "v0.1.0 (42)")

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

@Test
func logEntryFormatsTimestampAsHHMMSS() {
    let entry = LogEntry(level: .info, message: "Hello")
    #expect(entry.formattedTimestamp.count == 8)
    #expect(entry.formattedTimestamp.split(separator: ":").count == 3)
}

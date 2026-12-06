import Foundation
import PetitMacCore
import Testing

@Test
func overallProgressAveragesStepStatesSmoothly() {
    let steps: [SetupStepState] = [
        SetupStepState(id: .systemCheck, status: .completed(detail: "OK")),
        SetupStepState(id: .downloadTemplate, status: .inProgress(progress: 0.5, detail: "50 %")),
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

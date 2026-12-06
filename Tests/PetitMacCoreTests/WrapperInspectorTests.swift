import Foundation
import PetitMacCore
import Testing

@Test
func wrapperInspectorDetectsReadyWrapperAndLatestInstaller() throws {
    let tempHome = FileManager.default.temporaryDirectory.appendingPathComponent(
        "petitmac-home-\(UUID().uuidString)",
        isDirectory: true
    )
    let fileManager = FileManager.default
    try fileManager.createDirectory(at: tempHome, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: tempHome) }

    let wrapperURL = LauncherConfiguration.managedWrapperURL(homeDirectory: tempHome)
    let sharedSupport =
        wrapperURL
        .appendingPathComponent("Contents/SharedSupport", isDirectory: true)
    let wineDir = sharedSupport.appendingPathComponent("wine", isDirectory: true)
    let system32 = sharedSupport.appendingPathComponent(
        "prefix/drive_c/windows/system32",
        isDirectory: true
    )
    let hoyoPlay = sharedSupport.appendingPathComponent(
        "prefix/drive_c/Program Files/HoYoPlay",
        isDirectory: true
    )
    let downloads = tempHome.appendingPathComponent("Downloads", isDirectory: true)

    for dir in [wineDir, system32, hoyoPlay, downloads] {
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    try Data("wine sikarugir 11.0 (revision 1)\n".utf8).write(
        to: wineDir.appendingPathComponent("version")
    )
    try Data("reg".utf8).write(to: sharedSupport.appendingPathComponent("prefix/system.reg"))
    try Data("dll".utf8).write(to: system32.appendingPathComponent("vcruntime140.dll"))
    try Data("exe".utf8).write(to: hoyoPlay.appendingPathComponent("launcher.exe"))

    let installerURL = downloads.appendingPathComponent("PetitPlanet_install_ua_1234.exe")
    try Data("mz".utf8).write(to: installerURL)

    let inspector = WrapperInspector(homeDirectory: tempHome)
    let inspection = inspector.discoverPreferredWrapper()

    #expect(inspection.exists)
    #expect(inspection.wineVersion == "wine sikarugir 11.0 (revision 1)")
    #expect(inspection.hasPrefix)
    #expect(inspection.hasVCRuntime)
    #expect(inspection.hasHoYoPlay)
    #expect(inspection.isReadyToLaunch)
    #expect(
        inspector.detectInstallerInDownloads()?.resolvingSymlinksInPath()
            == installerURL.resolvingSymlinksInPath()
    )
}

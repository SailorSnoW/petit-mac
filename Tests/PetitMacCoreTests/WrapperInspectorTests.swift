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
    let paths = WrapperPaths(wrapperURL: wrapperURL)
    let downloads = tempHome.appendingPathComponent("Downloads", isDirectory: true)
    let hoyoPlayDir = paths.driveCURL.appendingPathComponent(
        "Program Files/HoYoPlay",
        isDirectory: true
    )

    for dir in [
        paths.wineURL,
        paths.vcRuntimeDLLURL.deletingLastPathComponent(),
        hoyoPlayDir,
        downloads,
    ] {
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    try Data("wine sikarugir 11.0 (revision 1)\n".utf8).write(to: paths.wineVersionURL)
    try Data("reg".utf8).write(to: paths.systemRegistryURL)
    try Data("dll".utf8).write(to: paths.vcRuntimeDLLURL)
    try Data("exe".utf8).write(to: hoyoPlayDir.appendingPathComponent("launcher.exe"))

    let installerURL = downloads.appendingPathComponent("PetitPlanet_install_ua_1234.exe")
    try Data("mz".utf8).write(to: installerURL)

    let inspector = WrapperInspector(homeDirectory: tempHome)
    let inspection = inspector.inspectManagedWrapper()

    #expect(inspection.exists)
    #expect(inspection.wineVersion == "wine sikarugir 11.0 (revision 1)")
    #expect(inspection.hasPrefix)
    #expect(inspection.hasVCRuntime)
    #expect(inspection.hasHoYoPlay)
    #expect(inspection.detectedLauncherPath == "/Program Files/HoYoPlay/launcher.exe")
    #expect(inspection.isReadyToLaunch)
    #expect(
        inspector.detectInstallerInDownloads()?.resolvingSymlinksInPath()
            == installerURL.resolvingSymlinksInPath()
    )
}

@Test
func wrapperInspectorDetectsCustomHoYoPlayInstallLocation() throws {
    let tempHome = FileManager.default.temporaryDirectory.appendingPathComponent(
        "petitmac-custom-\(UUID().uuidString)",
        isDirectory: true
    )
    let fileManager = FileManager.default
    try fileManager.createDirectory(at: tempHome, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: tempHome) }

    let wrapperURL = LauncherConfiguration.managedWrapperURL(homeDirectory: tempHome)
    let paths = WrapperPaths(wrapperURL: wrapperURL)
    let customHoYoPlayDir = paths.driveCURL.appendingPathComponent(
        "HoYoPlayCustom",
        isDirectory: true
    )

    for dir in [paths.wineURL, paths.prefixURL, customHoYoPlayDir] {
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    try Data("11.0_1".utf8).write(to: paths.wineVersionURL)
    try Data("reg".utf8).write(to: paths.systemRegistryURL)
    try Data("MZ".utf8).write(to: customHoYoPlayDir.appendingPathComponent("launcher.exe"))

    let inspector = WrapperInspector(homeDirectory: tempHome)
    let inspection = inspector.inspectManagedWrapper()

    #expect(inspection.hasHoYoPlay)
    #expect(inspection.detectedLauncherPath == "/HoYoPlayCustom/launcher.exe")
    #expect(inspection.isReadyToLaunch)
}

@Test
func wrapperInspectorRejectsWineBuiltinVCRuntimeStub() throws {
    let tempHome = FileManager.default.temporaryDirectory.appendingPathComponent(
        "petitmac-vcrun-\(UUID().uuidString)",
        isDirectory: true
    )
    let fileManager = FileManager.default
    try fileManager.createDirectory(at: tempHome, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: tempHome) }

    let wrapperURL = LauncherConfiguration.managedWrapperURL(homeDirectory: tempHome)
    let paths = WrapperPaths(wrapperURL: wrapperURL)
    for dir in [paths.wineURL, paths.vcRuntimeDLLURL.deletingLastPathComponent()] {
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    try Data("11.0_1".utf8).write(to: paths.wineVersionURL)
    try Data("reg".utf8).write(to: paths.systemRegistryURL)

    // Wine 11 creates a builtin stub vcruntime140.dll in every fresh prefix.
    var builtinStub = Data([0x4D, 0x5A])
    builtinStub.append(Data(repeating: 0, count: 62))
    builtinStub.append(Data("Wine builtin DLL\0".utf8))
    try builtinStub.write(to: paths.vcRuntimeDLLURL)

    let inspector = WrapperInspector(homeDirectory: tempHome)
    #expect(!inspector.inspectManagedWrapper().hasVCRuntime)

    // Native Microsoft vcruntime140.dll does not carry Wine's builtin marker.
    var nativeDLL = Data([0x4D, 0x5A])
    nativeDLL.append(Data("This program cannot be run in DOS mode.".utf8))
    try nativeDLL.write(to: paths.vcRuntimeDLLURL)

    #expect(inspector.inspectManagedWrapper().hasVCRuntime)
}

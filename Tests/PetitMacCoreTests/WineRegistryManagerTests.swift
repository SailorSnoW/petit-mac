import Foundation
import PetitMacCore
import Testing

@Test
func wineRegistryManagerAppliesRetinaDPIAndBorderlessLauncherWhilePreservingKeys() throws {
    let tempWrapper = FileManager.default.temporaryDirectory.appendingPathComponent(
        "petitmac-reg-\(UUID().uuidString).app",
        isDirectory: true
    )
    let paths = WrapperPaths(wrapperURL: tempWrapper)
    try FileManager.default.createDirectory(at: paths.prefixURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempWrapper) }

    let initialRegistry = """
        WINE REGISTRY Version 2
        ;; All keys relative to \\\\User\\\\S-1-5-21-0-0-0-1000

        #arch=win64

        [Control Panel\\\\Desktop] 1796605877
        #time=1dd85e7dcaa36e6
        "FontSmoothing"="2"

        [Software\\\\Wine\\\\Fonts] 1796605891
        #time=1dd85e7e4babefa
        "Codepages"="1252,850"
        "LogPixels"=dword:00000060

        [Software\\\\Wine\\\\Mac Driver] 1796605877
        #time=1dd85e7dcaa3f88
        "LeftCommandIsCtrl"="Y"
        "LeftOptionIsAlt"="Y"
        """
    try initialRegistry.write(to: paths.userRegistryURL, atomically: true, encoding: .utf8)

    #expect(WineRegistryManager.readRetinaMode(wrapperURL: tempWrapper) == nil)

    try WineRegistryManager.applyDisplaySettings(
        WineDisplaySettings(enableRetinaMode: true, hideLauncherTitleBar: true),
        launcherExecutableName: "launcher.exe",
        to: tempWrapper
    )

    #expect(WineRegistryManager.readRetinaMode(wrapperURL: tempWrapper) == true)

    let enabledContent = try String(contentsOf: paths.userRegistryURL, encoding: .utf8)
    #expect(enabledContent.contains(#""FontSmoothing"="2""#))
    #expect(enabledContent.contains(#""LeftCommandIsCtrl"="Y""#))
    #expect(enabledContent.contains(#""RetinaMode"="Y""#))
    #expect(enabledContent.contains(#""LogPixels"=dword:000000c0"#))
    #expect(!enabledContent.contains(#""LogPixels"=dword:00000060"#))
    #expect(
        enabledContent.contains(#"[Software\\Wine\\AppDefaults\\launcher.exe\\X11 Driver]"#)
    )
    #expect(
        enabledContent.contains(#"[Software\\Wine\\AppDefaults\\HYP.exe\\X11 Driver]"#)
    )
    #expect(enabledContent.contains(#""Decorated"="N""#))

    // Disabling Retina Mode resets LogPixels back to 96 DPI (0x60) and sets RetinaMode="N".
    try WineRegistryManager.applyDisplaySettings(
        WineDisplaySettings(enableRetinaMode: false, hideLauncherTitleBar: true),
        launcherExecutableName: "launcher.exe",
        to: tempWrapper
    )

    #expect(WineRegistryManager.readRetinaMode(wrapperURL: tempWrapper) == false)

    let disabledContent = try String(contentsOf: paths.userRegistryURL, encoding: .utf8)
    #expect(disabledContent.contains(#""RetinaMode"="N""#))
    #expect(disabledContent.contains(#""LogPixels"=dword:00000060"#))
    #expect(!disabledContent.contains(#""LogPixels"=dword:000000c0"#))

    // ensureDisplayDefaults must respect an explicit user choice ("N").
    try WineRegistryManager.ensureDisplayDefaults(
        defaultRetinaMode: true,
        launcherExecutableName: "launcher.exe",
        to: tempWrapper
    )
    #expect(WineRegistryManager.readRetinaMode(wrapperURL: tempWrapper) == false)
}

@Test
func wineRegistryManagerResolvesLauncherExecutableName() {
    #expect(
        WineRegistryManager.launcherExecutableName(from: "/Program Files/HoYoPlay/launcher.exe")
            == "launcher.exe"
    )
    #expect(
        WineRegistryManager.launcherExecutableName(from: "/Custom/HoYoPlay.exe")
            == "HoYoPlay.exe"
    )
    #expect(WineRegistryManager.launcherExecutableName(from: "/nothing.exe") == "launcher.exe")
    #expect(WineRegistryManager.launcherExecutableName(from: nil) == "launcher.exe")
}

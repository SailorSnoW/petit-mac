import Foundation
import PetitMacCore
import Testing

@Test
func wrapperPlistManagerPreservesUnknownKeysAndEnforcesDXMTDefaults() throws {
    let tempWrapper = FileManager.default.temporaryDirectory.appendingPathComponent(
        "petitmac-wrapper-\(UUID().uuidString).app",
        isDirectory: true
    )
    let contentsDir = tempWrapper.appendingPathComponent("Contents", isDirectory: true)
    try FileManager.default.createDirectory(at: contentsDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempWrapper) }

    let initialPlist: [String: Any] = [
        "CFBundleName": "Template",
        "CFBundleIdentifier": "com.sikarugir.Template",
        "Program Name and Path": "/nothing.exe",
        "D3DMETAL": 1,
        "DXVK": 1,
        "METAL_HUD": 0,
        "WINEMSYNC": 0,
        "CustomPreservedKey": "keep-me",
    ]
    let plistURL = WrapperPlistManager.infoPlistURL(for: tempWrapper)
    let rawData = try PropertyListSerialization.data(
        fromPropertyList: initialPlist,
        format: .xml,
        options: 0
    )
    try rawData.write(to: plistURL)

    let target = WrapperSettings(
        bundleName: "PetitPlanet",
        bundleIdentifier: "dev.petitmac.PetitPlanet",
        programPath: "/Program Files/HoYoPlay/launcher.exe",
        enableMetalHUD: true,
        enableMSync: true
    )
    try WrapperPlistManager.applySettings(target, to: tempWrapper)

    let reread = try WrapperPlistManager.readSettings(wrapperURL: tempWrapper)
    #expect(reread == target)

    let updatedData = try Data(contentsOf: plistURL)
    let dict =
        try PropertyListSerialization.propertyList(from: updatedData, format: nil) as? [String: Any]
    #expect(dict?["CustomPreservedKey"] as? String == "keep-me")
    #expect((dict?["D3DMETAL"] as? NSNumber)?.intValue == 0)
    #expect((dict?["DXVK"] as? NSNumber)?.intValue == 0)
    #expect((dict?["WINEESYNC"] as? NSNumber)?.intValue == 1)
    #expect((dict?["Winetricks silent"] as? NSNumber)?.intValue == 1)
}

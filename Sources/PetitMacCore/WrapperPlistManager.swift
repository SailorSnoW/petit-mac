import Foundation

public enum WrapperPlistError: LocalizedError {
    case plistNotFound(URL)
    case invalidFormat(URL)

    public var errorDescription: String? {
        switch self {
        case .plistNotFound(let url):
            "Info.plist introuvable : \(url.path)"
        case .invalidFormat(let url):
            "Format Info.plist invalide : \(url.path)"
        }
    }
}

public enum WrapperPlistManager {
    public static func infoPlistURL(for wrapperURL: URL) -> URL {
        wrapperURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist")
    }

    public static func readSettings(wrapperURL: URL) throws -> WrapperSettings {
        let plistURL = infoPlistURL(for: wrapperURL)
        let dict = try readDictionary(at: plistURL)

        return WrapperSettings(
            bundleName: dict["CFBundleName"] as? String ?? "PetitPlanet",
            bundleIdentifier: dict["CFBundleIdentifier"] as? String ?? "dev.petitmac.PetitPlanet",
            programPath: dict["Program Name and Path"] as? String ?? "/nothing.exe",
            enableMetalHUD: boolValue(dict["METAL_HUD"], default: false),
            enableMSync: boolValue(dict["WINEMSYNC"], default: true),
            enableD3DMetal: boolValue(dict["D3DMETAL"], default: false),
            enableDXVK: boolValue(dict["DXVK"], default: false)
        )
    }

    public static func applySettings(
        _ settings: WrapperSettings,
        to wrapperURL: URL
    ) throws {
        let plistURL = infoPlistURL(for: wrapperURL)
        var dict = try readDictionary(at: plistURL)

        dict["CFBundleName"] = settings.bundleName
        dict["CFBundleIdentifier"] = settings.bundleIdentifier
        dict["Program Name and Path"] = settings.programPath
        dict["METAL_HUD"] = settings.enableMetalHUD ? 1 : 0
        dict["WINEMSYNC"] = settings.enableMSync ? 1 : 0
        dict["WINEESYNC"] = 1
        dict["D3DMETAL"] = settings.enableD3DMetal ? 1 : 0
        dict["DXVK"] = settings.enableDXVK ? 1 : 0
        dict["Winetricks silent"] = 1

        let data = try PropertyListSerialization.data(
            fromPropertyList: dict,
            format: .xml,
            options: 0
        )
        try data.write(to: plistURL, options: .atomic)
    }

    private static func readDictionary(at plistURL: URL) throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: plistURL.path) else {
            throw WrapperPlistError.plistNotFound(plistURL)
        }
        let data = try Data(contentsOf: plistURL)
        let object = try PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        )
        guard let dict = object as? [String: Any] else {
            throw WrapperPlistError.invalidFormat(plistURL)
        }
        return dict
    }

    private static func boolValue(_ raw: Any?, default defaultValue: Bool) -> Bool {
        if let number = raw as? NSNumber {
            return number.intValue != 0
        }
        if let bool = raw as? Bool {
            return bool
        }
        return defaultValue
    }
}

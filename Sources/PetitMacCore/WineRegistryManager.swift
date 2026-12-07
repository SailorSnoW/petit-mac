import Foundation

public enum WineRegistryError: LocalizedError {
    case registryNotFound(URL)

    public var errorDescription: String? {
        switch self {
        case .registryNotFound(let url):
            "Wine registry not found: \(url.path)"
        }
    }
}

public struct WineDisplaySettings: Sendable, Equatable {
    public var enableRetinaMode: Bool
    public var hideLauncherTitleBar: Bool

    public init(
        enableRetinaMode: Bool = true,
        hideLauncherTitleBar: Bool = true
    ) {
        self.enableRetinaMode = enableRetinaMode
        self.hideLauncherTitleBar = hideLauncherTitleBar
    }
}

public enum WineRegistryManager {
    private static let macDriverSection = #"Software\\Wine\\Mac Driver"#
    private static let desktopSection = #"Control Panel\\Desktop"#
    private static let wineFontsSection = #"Software\\Wine\\Fonts"#
    private static let retinaLogPixels = "dword:000000c0"  // 192 DPI (200%)
    private static let standardLogPixels = "dword:00000060"  // 96 DPI (100%)

    public static func userRegistryURL(for wrapperURL: URL) -> URL {
        WrapperPaths(wrapperURL: wrapperURL).userRegistryURL
    }

    public static func userRegistryURL(inPrefix prefixURL: URL) -> URL {
        prefixURL.appendingPathComponent("user.reg")
    }

    public static func readRetinaMode(wrapperURL: URL) -> Bool? {
        readRetinaMode(userRegistryURL: userRegistryURL(for: wrapperURL))
    }

    public static func readRetinaMode(prefixURL: URL) -> Bool? {
        readRetinaMode(userRegistryURL: userRegistryURL(inPrefix: prefixURL))
    }

    private static func readRetinaMode(userRegistryURL registryURL: URL) -> Bool? {
        guard let content = try? String(contentsOf: registryURL, encoding: .utf8) else {
            return nil
        }
        guard
            let raw = readValue(
                in: content,
                section: macDriverSection,
                key: "RetinaMode"
            )
        else {
            return nil
        }
        let unquoted = unquoteStringValue(raw).lowercased()
        if unquoted == "y" || unquoted == "1" || unquoted == "true" {
            return true
        }
        if unquoted == "n" || unquoted == "0" || unquoted == "false" {
            return false
        }
        return nil
    }

    public static func applyPrefixSettings(
        enableRetinaMode: Bool,
        windowsVersion: String = "win11",
        toPrefix prefixURL: URL
    ) throws {
        let registryURL = userRegistryURL(inPrefix: prefixURL)
        guard FileManager.default.fileExists(atPath: registryURL.path) else {
            throw WineRegistryError.registryNotFound(registryURL)
        }

        let original = try String(contentsOf: registryURL, encoding: .utf8)
        var updated = original

        let retinaValue = enableRetinaMode ? #""Y""# : #""N""#
        let logPixelsValue = enableRetinaMode ? retinaLogPixels : standardLogPixels

        updated = setValue(
            in: updated,
            section: macDriverSection,
            key: "RetinaMode",
            rawValue: retinaValue
        )
        updated = setValue(
            in: updated,
            section: desktopSection,
            key: "LogPixels",
            rawValue: logPixelsValue
        )
        updated = setValue(
            in: updated,
            section: wineFontsSection,
            key: "LogPixels",
            rawValue: logPixelsValue
        )
        updated = setValue(
            in: updated,
            section: #"Software\\Wine"#,
            key: "Version",
            rawValue: "\"\(windowsVersion)\""
        )

        if updated != original {
            try updated.write(to: registryURL, atomically: true, encoding: .utf8)
        }
    }

    public static func applyDisplaySettings(
        _ settings: WineDisplaySettings,
        launcherExecutableName: String = "launcher.exe",
        to wrapperURL: URL
    ) throws {
        let registryURL = userRegistryURL(for: wrapperURL)
        guard FileManager.default.fileExists(atPath: registryURL.path) else {
            throw WineRegistryError.registryNotFound(registryURL)
        }

        let original = try String(contentsOf: registryURL, encoding: .utf8)
        var updated = original

        let retinaValue = settings.enableRetinaMode ? #""Y""# : #""N""#
        let logPixelsValue = settings.enableRetinaMode ? retinaLogPixels : standardLogPixels
        let decoratedValue = settings.hideLauncherTitleBar ? #""N""# : #""Y""#

        updated = setValue(
            in: updated,
            section: macDriverSection,
            key: "RetinaMode",
            rawValue: retinaValue
        )
        updated = setValue(
            in: updated,
            section: desktopSection,
            key: "LogPixels",
            rawValue: logPixelsValue
        )
        updated = setValue(
            in: updated,
            section: wineFontsSection,
            key: "LogPixels",
            rawValue: logPixelsValue
        )
        for executableName in borderlessLauncherExecutables(primary: launcherExecutableName) {
            updated = setValue(
                in: updated,
                section: appDefaultsX11Section(for: executableName),
                key: "Decorated",
                rawValue: decoratedValue
            )
        }

        if updated != original {
            try updated.write(to: registryURL, atomically: true, encoding: .utf8)
        }
    }

    /// Applies recommended Retina/HiDPI and borderless HoYoPlay defaults to an existing prefix
    /// without overriding an explicit user choice for `RetinaMode`.
    public static func ensureDisplayDefaults(
        defaultRetinaMode: Bool = true,
        launcherExecutableName: String = "launcher.exe",
        to wrapperURL: URL
    ) throws {
        let registryURL = userRegistryURL(for: wrapperURL)
        guard FileManager.default.fileExists(atPath: registryURL.path) else {
            return
        }

        let original = try String(contentsOf: registryURL, encoding: .utf8)
        var updated = original

        let existingRetina = readRetinaMode(wrapperURL: wrapperURL)
        let effectiveRetina = existingRetina ?? defaultRetinaMode
        if existingRetina == nil {
            let retinaValue = effectiveRetina ? #""Y""# : #""N""#
            let logPixelsValue = effectiveRetina ? retinaLogPixels : standardLogPixels
            updated = setValue(
                in: updated,
                section: macDriverSection,
                key: "RetinaMode",
                rawValue: retinaValue
            )
            updated = setValue(
                in: updated,
                section: desktopSection,
                key: "LogPixels",
                rawValue: logPixelsValue
            )
            updated = setValue(
                in: updated,
                section: wineFontsSection,
                key: "LogPixels",
                rawValue: logPixelsValue
            )
        }

        for executableName in borderlessLauncherExecutables(primary: launcherExecutableName) {
            let appSection = appDefaultsX11Section(for: executableName)
            if readValue(in: updated, section: appSection, key: "Decorated") == nil {
                updated = setValue(
                    in: updated,
                    section: appSection,
                    key: "Decorated",
                    rawValue: #""N""#
                )
            }
        }

        if updated != original {
            try updated.write(to: registryURL, atomically: true, encoding: .utf8)
        }
    }

    public static func launcherExecutableName(from programPath: String?) -> String {
        guard let programPath, !programPath.isEmpty else {
            return "launcher.exe"
        }
        let candidate = (programPath as NSString).lastPathComponent
        if candidate.lowercased().hasSuffix(".exe"),
            candidate.lowercased() != "nothing.exe"
        {
            return candidate
        }
        return "launcher.exe"
    }

    private static func borderlessLauncherExecutables(primary: String) -> [String] {
        // HoYoPlay's `launcher.exe` is a bootstrapper that spawns `HYP.exe` for the actual UI window.
        var result: [String] = []
        for candidate in [primary, "HYP.exe"] {
            if !result.contains(where: { $0.caseInsensitiveCompare(candidate) == .orderedSame }) {
                result.append(candidate)
            }
        }
        return result
    }

    private static func appDefaultsX11Section(for executableName: String) -> String {
        #"Software\\Wine\\AppDefaults\\\#(executableName)\\X11 Driver"#
    }

    private static func readValue(
        in content: String,
        section: String,
        key: String
    ) -> String? {
        let lines = content.components(separatedBy: "\n")
        let keyPrefix = "\"\(key)\"=".lowercased()
        var inTargetSection = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if let headerSection = parseSectionHeader(trimmed) {
                inTargetSection = headerSection.caseInsensitiveCompare(section) == .orderedSame
                continue
            }
            guard inTargetSection else { continue }
            if trimmed.lowercased().hasPrefix(keyPrefix) {
                let valueStart = trimmed.index(trimmed.startIndex, offsetBy: keyPrefix.count)
                return String(trimmed[valueStart...])
            }
        }
        return nil
    }

    private static func setValue(
        in content: String,
        section: String,
        key: String,
        rawValue: String
    ) -> String {
        let lineEnding = content.contains("\r\n") ? "\r\n" : "\n"
        var lines = content.components(separatedBy: lineEnding)
        let keyPrefix = "\"\(key)\"=".lowercased()
        let formattedEntry = "\"\(key)\"=\(rawValue)"

        var sectionStartIndex: Int?
        var sectionEndIndex: Int?

        for index in lines.indices {
            let trimmed = lines[index].trimmingCharacters(in: .whitespacesAndNewlines)
            if let headerSection = parseSectionHeader(trimmed) {
                if sectionStartIndex != nil {
                    sectionEndIndex = index
                    break
                }
                if headerSection.caseInsensitiveCompare(section) == .orderedSame {
                    sectionStartIndex = index
                }
            }
        }

        if let start = sectionStartIndex {
            let end = sectionEndIndex ?? lines.count
            for index in (start + 1)..<end {
                let trimmed = lines[index].trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.lowercased().hasPrefix(keyPrefix) {
                    lines[index] = formattedEntry
                    return lines.joined(separator: lineEnding)
                }
            }

            // Insert right after the last non-empty line inside the target section.
            var insertIndex = end
            while insertIndex > start + 1
                && lines[insertIndex - 1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                insertIndex -= 1
            }
            lines.insert(formattedEntry, at: insertIndex)
            return lines.joined(separator: lineEnding)
        }

        // Section not present yet: append cleanly at the end of the registry file.
        while let last = lines.last, last.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.removeLast()
        }
        if !lines.isEmpty {
            lines.append("")
        }
        lines.append("[\(section)]")
        lines.append(formattedEntry)
        lines.append("")
        return lines.joined(separator: lineEnding)
    }

    private static func parseSectionHeader(_ trimmedLine: String) -> String? {
        guard trimmedLine.hasPrefix("["),
            let closingBracket = trimmedLine.firstIndex(of: "]")
        else {
            return nil
        }
        let start = trimmedLine.index(after: trimmedLine.startIndex)
        return String(trimmedLine[start..<closingBracket])
    }

    private static func unquoteStringValue(_ value: String) -> String {
        if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
            return String(value.dropFirst().dropLast())
        }
        return value
    }
}

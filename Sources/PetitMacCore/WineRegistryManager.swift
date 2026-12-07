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

public enum WineRegistryManager {
    private static let macDriverSection = #"Software\\Wine\\Mac Driver"#
    private static let desktopSection = #"Control Panel\\Desktop"#
    private static let wineFontsSection = #"Software\\Wine\\Fonts"#
    private static let wineSection = #"Software\\Wine"#
    private static let retinaLogPixels = "dword:000000c0"  // 192 DPI (200%)
    private static let standardLogPixels = "dword:00000060"  // 96 DPI (100%)

    public static func userRegistryURL(inPrefix prefixURL: URL) -> URL {
        prefixURL.appendingPathComponent("user.reg")
    }

    public static func readRetinaMode(prefixURL: URL) -> Bool? {
        let registryURL = userRegistryURL(inPrefix: prefixURL)
        guard let content = try? String(contentsOf: registryURL, encoding: .utf8),
            let raw = readValue(in: content, section: macDriverSection, key: "RetinaMode")
        else {
            return nil
        }
        switch unquoteStringValue(raw).lowercased() {
        case "y", "1", "true":
            return true
        case "n", "0", "false":
            return false
        default:
            return nil
        }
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
        let lineEnding = Self.detectLineEnding(in: original)
        var lines = original.components(separatedBy: "\n").map { line in
            line.hasSuffix("\r") ? String(line.dropLast()) : line
        }

        let retinaValue = enableRetinaMode ? #""Y""# : #""N""#
        let logPixelsValue = enableRetinaMode ? retinaLogPixels : standardLogPixels

        setValue(
            in: &lines,
            section: macDriverSection,
            key: "RetinaMode",
            rawValue: retinaValue
        )
        setValue(
            in: &lines,
            section: desktopSection,
            key: "LogPixels",
            rawValue: logPixelsValue
        )
        setValue(
            in: &lines,
            section: wineFontsSection,
            key: "LogPixels",
            rawValue: logPixelsValue
        )
        setValue(
            in: &lines,
            section: wineSection,
            key: "Version",
            rawValue: "\"\(windowsVersion)\""
        )

        let updated = lines.joined(separator: lineEnding)
        if updated != original {
            try updated.write(to: registryURL, atomically: true, encoding: .utf8)
        }
    }

    private static func detectLineEnding(in content: String) -> String {
        let utf8 = content.utf8
        if let firstLF = utf8.firstIndex(of: 0x0A),
            firstLF > utf8.startIndex,
            utf8[utf8.index(before: firstLF)] == 0x0D
        {
            return "\r\n"
        }
        return "\n"
    }

    private static func readValue(
        in content: String,
        section: String,
        key: String
    ) -> String? {
        let lines = content.components(separatedBy: "\n")
        let keyPrefix = "\"\(key)\"="
        var inTargetSection = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if let headerSection = parseSectionHeader(trimmed) {
                inTargetSection = headerSection.caseInsensitiveCompare(section) == .orderedSame
                continue
            }
            guard inTargetSection else { continue }
            if let range = trimmed.range(of: keyPrefix, options: [.anchored, .caseInsensitive]) {
                return String(trimmed[range.upperBound...])
            }
        }
        return nil
    }

    private static func setValue(
        in lines: inout [String],
        section: String,
        key: String,
        rawValue: String
    ) {
        let keyPrefix = "\"\(key)\"="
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
                if trimmed.range(of: keyPrefix, options: [.anchored, .caseInsensitive]) != nil {
                    lines[index] = formattedEntry
                    return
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
            return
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

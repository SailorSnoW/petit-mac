import Foundation

public struct DownloadProgress: Sendable, Equatable {
    public let bytesReceived: Int64
    public let totalBytes: Int64
    public let bytesPerSecond: Double

    public init(bytesReceived: Int64, totalBytes: Int64, bytesPerSecond: Double) {
        self.bytesReceived = bytesReceived
        self.totalBytes = totalBytes
        self.bytesPerSecond = bytesPerSecond
    }

    public var fractionCompleted: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(bytesReceived) / Double(totalBytes), 0), 1)
    }

    public var formattedSummary: String {
        let received = ByteCountFormatter.string(fromByteCount: bytesReceived, countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
        if bytesPerSecond > 1024 {
            let speed = ByteCountFormatter.string(
                fromByteCount: Int64(bytesPerSecond),
                countStyle: .file
            )
            return "\(received) / \(total) · \(speed)/s"
        }
        return "\(received) / \(total)"
    }
}

public struct SystemStatus: Sendable, Equatable {
    public let isAppleSilicon: Bool
    public let macOSVersion: String
    public let isMacOSSupported: Bool
    public let isRosettaInstalled: Bool
    public let isVirtualMachine: Bool

    public init(
        isAppleSilicon: Bool,
        macOSVersion: String,
        isMacOSSupported: Bool,
        isRosettaInstalled: Bool,
        isVirtualMachine: Bool = false
    ) {
        self.isAppleSilicon = isAppleSilicon
        self.macOSVersion = macOSVersion
        self.isMacOSSupported = isMacOSSupported
        self.isRosettaInstalled = isRosettaInstalled
        self.isVirtualMachine = isVirtualMachine
    }

    public var isReady: Bool {
        isMacOSSupported && (!isAppleSilicon || isRosettaInstalled)
    }
}

public struct AppVersion: Sendable, Equatable {
    public let shortVersion: String?
    public let buildNumber: String?

    public init(shortVersion: String?, buildNumber: String? = nil) {
        let trimmedShort = shortVersion?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBuild = buildNumber?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.shortVersion = trimmedShort?.isEmpty == false ? trimmedShort : nil
        self.buildNumber = trimmedBuild?.isEmpty == false ? trimmedBuild : nil
    }

    public init(infoDictionary: [String: Any]?) {
        self.init(
            shortVersion: infoDictionary?["CFBundleShortVersionString"] as? String,
            buildNumber: infoDictionary?["CFBundleVersion"] as? String
        )
    }

    public static var current: AppVersion {
        AppVersion(infoDictionary: Bundle.main.infoDictionary)
    }

    public var displayLabel: String {
        guard let shortVersion else { return "dev" }
        let normalized =
            shortVersion.hasPrefix("v") || shortVersion.hasPrefix("V")
            ? String(shortVersion.dropFirst())
            : shortVersion
        guard !normalized.isEmpty else { return "dev" }
        return "v\(normalized)"
    }

    public var detailedLabel: String {
        guard let buildNumber, displayLabel != "dev" else { return displayLabel }
        return "\(displayLabel) (\(buildNumber))"
    }
}

public enum WineVersionParser {
    public static func versionNumbers(in raw: String) -> [Int] {
        let stripped = raw.replacing(/^(?i)ws\d+/, with: "")
        return stripped.matches(of: /\d+/).compactMap { Int($0.output) }
    }

    public static func shortLabel(for raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "Wine 11" }
        let numbers = versionNumbers(in: raw)
        if numbers.count >= 2 {
            return "Wine \(numbers[0]).\(numbers[1])"
        }
        if let first = numbers.first {
            return "Wine \(first)"
        }
        return raw
    }

    public static func isVersion(_ installedRaw: String, olderThan pinnedRaw: String) -> Bool {
        let installed = versionNumbers(in: installedRaw)
        let pinned = versionNumbers(in: pinnedRaw)
        guard !installed.isEmpty, !pinned.isEmpty else { return false }
        let count = max(installed.count, pinned.count)
        for index in 0..<count {
            let lhs = index < installed.count ? installed[index] : 0
            let rhs = index < pinned.count ? pinned[index] : 0
            if lhs != rhs {
                return lhs < rhs
            }
        }
        return false
    }
}

public struct LogEntry: Identifiable, Sendable, Equatable {
    public enum Level: String, Sendable {
        case info
        case command
        case warning
        case error
    }

    public let id: UUID
    public let timestamp: Date
    public let level: Level
    public let message: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        level: Level = .info,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.message = message
    }

    public var formattedTimestamp: String {
        timestamp.formatted(Self.timestampFormat)
    }

    private static let timestampFormat = Date.VerbatimFormatStyle(
        format:
            "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
        locale: Locale(identifier: "en_US_POSIX"),
        timeZone: .current,
        calendar: .current
    )
}

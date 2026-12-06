import Foundation

public struct WrapperInspector: Sendable {
    private let homeDirectory: URL

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeDirectory = homeDirectory
    }

    public func inspectSystem() -> SystemStatus {
        let osVersion = ProcessInfo.processInfo.operatingSystemVersion
        let versionText =
            "\(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion)"
        let isSupported =
            osVersion.majorVersion > 14
            || (osVersion.majorVersion == 14 && osVersion.minorVersion >= 6)

        #if arch(arm64)
            let isAppleSilicon = true
        #else
            let isAppleSilicon = false
        #endif

        let rosettaRuntimeExists = FileManager.default.fileExists(
            atPath: "/Library/Apple/usr/libexec/oah/libRosettaRuntime"
        )

        return SystemStatus(
            isAppleSilicon: isAppleSilicon,
            macOSVersion: versionText,
            isMacOSSupported: isSupported,
            isRosettaInstalled: !isAppleSilicon || rosettaRuntimeExists
        )
    }

    public func inspectWrapper(at wrapperURL: URL) -> WrapperInspection {
        let fileManager = FileManager.default
        let exists = fileManager.fileExists(atPath: wrapperURL.path)
        guard exists else {
            return WrapperInspection(
                wrapperURL: wrapperURL,
                exists: false,
                wineVersion: nil,
                hasPrefix: false,
                hasVCRuntime: false,
                hasHoYoPlay: false,
                settings: nil
            )
        }

        let contentsURL = wrapperURL.appendingPathComponent("Contents", isDirectory: true)
        let sharedSupportURL = contentsURL.appendingPathComponent(
            "SharedSupport",
            isDirectory: true
        )
        let wineVersionURL =
            sharedSupportURL
            .appendingPathComponent("wine", isDirectory: true)
            .appendingPathComponent("version")
        let wineVersion = (try? String(contentsOf: wineVersionURL, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let prefixURL = sharedSupportURL.appendingPathComponent("prefix", isDirectory: true)
        let driveCURL = prefixURL.appendingPathComponent("drive_c", isDirectory: true)
        let hasPrefix = fileManager.fileExists(
            atPath: prefixURL.appendingPathComponent("system.reg").path
        )

        let vcRuntimeURL =
            driveCURL
            .appendingPathComponent("windows", isDirectory: true)
            .appendingPathComponent("system32", isDirectory: true)
            .appendingPathComponent("vcruntime140.dll")
        let hasVCRuntime = fileManager.fileExists(atPath: vcRuntimeURL.path)

        let hoyoPlayLauncherURL =
            driveCURL
            .appendingPathComponent("Program Files", isDirectory: true)
            .appendingPathComponent("HoYoPlay", isDirectory: true)
            .appendingPathComponent("launcher.exe")
        let hasHoYoPlay = fileManager.fileExists(atPath: hoyoPlayLauncherURL.path)

        let settings = try? WrapperPlistManager.readSettings(wrapperURL: wrapperURL)

        return WrapperInspection(
            wrapperURL: wrapperURL,
            exists: true,
            wineVersion: wineVersion?.isEmpty == false ? wineVersion : nil,
            hasPrefix: hasPrefix,
            hasVCRuntime: hasVCRuntime,
            hasHoYoPlay: hasHoYoPlay,
            settings: settings
        )
    }

    public func discoverPreferredWrapper(
        wrapperName: String = LauncherConfiguration.defaultConfiguration.wrapperName
    ) -> WrapperInspection {
        let managedURL = LauncherConfiguration.managedWrapperURL(
            wrapperName: wrapperName,
            homeDirectory: homeDirectory
        )
        let managedInspection = inspectWrapper(at: managedURL)
        if managedInspection.exists {
            return managedInspection
        }

        let sikarugirURL = LauncherConfiguration.sikarugirWrapperURL(
            wrapperName: wrapperName,
            homeDirectory: homeDirectory
        )
        let sikarugirInspection = inspectWrapper(at: sikarugirURL)
        if sikarugirInspection.exists {
            return sikarugirInspection
        }

        return managedInspection
    }

    public func detectInstallerInDownloads(
        downloadsDirectory: URL? = nil
    ) -> URL? {
        let directory =
            downloadsDirectory
            ?? homeDirectory.appendingPathComponent("Downloads", isDirectory: true)

        guard
            let items = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
        else {
            return nil
        }

        let candidates = items.filter { url in
            guard url.pathExtension.lowercased() == "exe" else { return false }
            let lower = url.lastPathComponent.lowercased()
            return lower.contains("petitplanet") || lower.contains("hoyoplay")
        }

        return candidates.max { lhs, rhs in
            let lhsDate =
                (try? lhs.resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate) ?? .distantPast
            let rhsDate =
                (try? rhs.resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate) ?? .distantPast
            return lhsDate < rhsDate
        }
    }
}

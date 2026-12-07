import Darwin
import Foundation

public protocol WrapperInspecting: Sendable {
    func inspectSystem() -> SystemStatus
    func inspectWrapper(at wrapperURL: URL) -> WrapperInspection
    func inspectManagedWrapper(wrapperName: String) -> WrapperInspection
    func detectInstallerInDownloads(downloadsDirectory: URL?) -> URL?
}

extension WrapperInspecting {
    public func inspectManagedWrapper(
        wrapperName: String = LauncherConfiguration.defaultConfiguration.wrapperName
    ) -> WrapperInspection {
        inspectManagedWrapper(wrapperName: wrapperName)
    }

    public func detectInstallerInDownloads(
        downloadsDirectory: URL? = nil
    ) -> URL? {
        detectInstallerInDownloads(downloadsDirectory: downloadsDirectory)
    }
}

public struct WrapperInspector: WrapperInspecting {
    private let homeDirectory: URL
    private let preferredLauncherPath: String

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        preferredLauncherPath: String = LauncherConfiguration.defaultConfiguration
            .launcherExecutablePath
    ) {
        self.homeDirectory = homeDirectory
        self.preferredLauncherPath = preferredLauncherPath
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
            isRosettaInstalled: !isAppleSilicon || rosettaRuntimeExists,
            isVirtualMachine: Self.isRunningInVirtualMachine()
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
                detectedLauncherPath: nil,
                settings: nil
            )
        }

        let paths = WrapperPaths(wrapperURL: wrapperURL)
        let wineVersion = (try? String(contentsOf: paths.wineVersionURL, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let hasPrefix = fileManager.fileExists(atPath: paths.systemRegistryURL.path)
        let hasVCRuntime = Self.hasNativeVCRuntime(at: paths.vcRuntimeDLLURL)
        var settings = try? WrapperPlistManager.readSettings(wrapperURL: wrapperURL)
        if var resolvedSettings = settings,
            let retinaMode = WineRegistryManager.readRetinaMode(wrapperURL: wrapperURL)
        {
            resolvedSettings.enableRetinaMode = retinaMode
            settings = resolvedSettings
        }
        let detectedLauncherPath = detectHoYoPlayLauncherPath(
            paths: paths,
            configuredProgramPath: settings?.programPath
        )

        return WrapperInspection(
            wrapperURL: wrapperURL,
            exists: true,
            wineVersion: wineVersion?.isEmpty == false ? wineVersion : nil,
            hasPrefix: hasPrefix,
            hasVCRuntime: hasVCRuntime,
            hasHoYoPlay: detectedLauncherPath != nil,
            detectedLauncherPath: detectedLauncherPath,
            settings: settings
        )
    }

    public func inspectManagedWrapper(
        wrapperName: String = LauncherConfiguration.defaultConfiguration.wrapperName
    ) -> WrapperInspection {
        let managedURL = LauncherConfiguration.managedWrapperURL(
            wrapperName: wrapperName,
            homeDirectory: homeDirectory
        )
        return inspectWrapper(at: managedURL)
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

    private func detectHoYoPlayLauncherPath(
        paths: WrapperPaths,
        configuredProgramPath: String?
    ) -> String? {
        let fileManager = FileManager.default
        var candidates: [String] = [
            preferredLauncherPath,
            "/Program Files/HoYoPlay/launcher.exe",
            "/Program Files (x86)/HoYoPlay/launcher.exe",
        ]

        if let configuredProgramPath,
            configuredProgramPath != "/nothing.exe",
            configuredProgramPath.lowercased().hasSuffix(".exe")
        {
            candidates.append(configuredProgramPath)
        }

        var seen = Set<String>()
        for candidate in candidates where seen.insert(candidate).inserted {
            let fileURL = paths.driveCFileURL(relativeProgramPath: candidate)
            if fileManager.fileExists(atPath: fileURL.path) {
                return candidate
            }
        }

        // Fallback shallow search in drive_c root and Program Files folders for custom install paths.
        let searchRoots: [(url: URL, relativePrefix: String)] = [
            (paths.driveCURL, ""),
            (
                paths.driveCURL.appendingPathComponent("Program Files", isDirectory: true),
                "/Program Files"
            ),
            (
                paths.driveCURL.appendingPathComponent("Program Files (x86)", isDirectory: true),
                "/Program Files (x86)"
            ),
        ]
        for root in searchRoots {
            guard
                let folders = try? fileManager.contentsOfDirectory(
                    at: root.url,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                )
            else {
                continue
            }
            for folder in folders where folder.lastPathComponent.lowercased().contains("hoyoplay") {
                let candidateURL = folder.appendingPathComponent("launcher.exe")
                if fileManager.fileExists(atPath: candidateURL.path) {
                    return "\(root.relativePrefix)/\(folder.lastPathComponent)/launcher.exe"
                }
            }
        }

        return nil
    }

    /// Distinguishes Microsoft's native `vcruntime140.dll` from Wine's builtin stub DLL,
    /// which Wine creates in every fresh prefix with a `"Wine builtin DLL"` DOS stub marker.
    private static func hasNativeVCRuntime(at dllURL: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: dllURL) else {
            return false
        }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 4096), !header.isEmpty else {
            return false
        }
        if header.range(of: wineBuiltinMarker) != nil
            || header.range(of: winePlaceholderMarker) != nil
        {
            return false
        }
        return true
    }

    private static func isRunningInVirtualMachine() -> Bool {
        var vmmPresent: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let status = sysctlbyname("kern.hv_vmm_present", &vmmPresent, &size, nil, 0)
        return status == 0 && vmmPresent == 1
    }

    private static let wineBuiltinMarker = Data("Wine builtin DLL".utf8)
    private static let winePlaceholderMarker = Data("Wine placeholder DLL".utf8)
}

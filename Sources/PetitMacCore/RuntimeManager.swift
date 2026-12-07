import Foundation

public struct RuntimeInspection: Equatable, Sendable {
    public let runtimeRoot: URL
    public let prefixURL: URL
    public let wineBundleURL: URL
    public let wineBinaryURL: URL?
    public let wineserverURL: URL?
    public let wineVersion: String?
    public let isPrefixInitialized: Bool
    public let steamShimURL: URL?

    public init(
        runtimeRoot: URL,
        prefixURL: URL,
        wineBundleURL: URL,
        wineBinaryURL: URL?,
        wineserverURL: URL?,
        wineVersion: String?,
        isPrefixInitialized: Bool,
        steamShimURL: URL?
    ) {
        self.runtimeRoot = runtimeRoot
        self.prefixURL = prefixURL
        self.wineBundleURL = wineBundleURL
        self.wineBinaryURL = wineBinaryURL
        self.wineserverURL = wineserverURL
        self.wineVersion = wineVersion
        self.isPrefixInitialized = isPrefixInitialized
        self.steamShimURL = steamShimURL
    }

    public var isWineInstalled: Bool {
        wineBinaryURL != nil && wineserverURL != nil
    }

    public var isSteamShimInstalled: Bool {
        steamShimURL != nil
    }

    public var isReadyForDirectLaunch: Bool {
        isWineInstalled && isPrefixInitialized
    }

    public var shortWineLabel: String {
        WineVersionParser.shortLabel(for: wineVersion)
    }

    public func needsEngineUpgrade(pinnedVersion: String) -> Bool {
        guard isWineInstalled, let wineVersion else { return false }
        let installed = WineVersionParser.versionNumbers(in: wineVersion)
        let pinned = WineVersionParser.versionNumbers(in: pinnedVersion)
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

public struct RuntimeSetupProgress: Equatable, Sendable {
    public let fractionCompleted: Double
    public let title: String
    public let detail: String

    public init(fractionCompleted: Double, title: String, detail: String) {
        self.fractionCompleted = min(max(fractionCompleted, 0), 1)
        self.title = title
        self.detail = detail
    }
}

public enum RuntimeManagerError: LocalizedError, Equatable {
    case wineBinaryMissing
    case steamShimMissing
    case extractionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .wineBinaryMissing:
            "Wine executable could not be found inside the extracted runtime bundle."
        case .steamShimMissing:
            "steam64.exe could not be found inside the extracted compatibility shim archive."
        case .extractionFailed(let detail):
            "Runtime extraction failed: \(detail)"
        }
    }
}

public struct RuntimeManager: Sendable {
    public let engineArtifact: UpstreamArtifact
    public let steamShimArtifact: UpstreamArtifact
    public let runtimeRoot: URL
    public let prefixURL: URL
    public let cacheDirectory: URL

    private let downloader: any ArtifactDownloading
    private let runner: any CommandRunning

    public init(
        engineArtifact: UpstreamArtifact = LauncherConfiguration.pinnedEngine,
        steamShimArtifact: UpstreamArtifact = LauncherConfiguration.pinnedSteamShim,
        runtimeRoot: URL = LauncherConfiguration.runtimeDirectoryURL(),
        prefixURL: URL = LauncherConfiguration.winePrefixURL(),
        cacheDirectory: URL = LauncherConfiguration.cacheDirectoryURL(),
        downloader: any ArtifactDownloading = URLSessionArtifactDownloader(),
        runner: any CommandRunning = ProcessCommandRunner()
    ) {
        self.engineArtifact = engineArtifact
        self.steamShimArtifact = steamShimArtifact
        self.runtimeRoot = runtimeRoot
        self.prefixURL = prefixURL
        self.cacheDirectory = cacheDirectory
        self.downloader = downloader
        self.runner = runner
    }

    public func inspect() -> RuntimeInspection {
        let fileManager = FileManager.default
        let wineBundle = runtimeRoot.appendingPathComponent("wswine.bundle", isDirectory: true)
        let wineBin = findWineBinary(in: wineBundle)
        let wineserver = findWineserverBinary(in: wineBundle)

        let versionURL = wineBundle.appendingPathComponent("version")
        let wineVersion = (try? String(contentsOf: versionURL, encoding: .utf8))?
            .split(separator: "\n")
            .first
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }

        let systemReg = prefixURL.appendingPathComponent("system.reg")
        let isPrefixInit = fileManager.fileExists(atPath: systemReg.path)

        let steamShimDir = runtimeRoot.appendingPathComponent("steam-shim", isDirectory: true)
        let steamShimURL = findSteam64Executable(in: steamShimDir)

        return RuntimeInspection(
            runtimeRoot: runtimeRoot,
            prefixURL: prefixURL,
            wineBundleURL: wineBundle,
            wineBinaryURL: wineBin,
            wineserverURL: wineserver,
            wineVersion: wineVersion,
            isPrefixInitialized: isPrefixInit,
            steamShimURL: steamShimURL
        )
    }

    public func installOrRepairRuntime(
        includeSteamShim: Bool,
        enableRetinaMode: Bool,
        onProgress: @escaping @Sendable (RuntimeSetupProgress) -> Void,
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) async throws -> RuntimeInspection {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: runtimeRoot, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)

        var current = inspect()

        if !current.isWineInstalled
            || current.needsEngineUpgrade(pinnedVersion: engineArtifact.version)
        {
            try await installWineEngine(
                progressBase: 0.0,
                progressSpan: 0.65,
                onProgress: onProgress,
                onLog: onLog
            )
            current = inspect()
        }

        if includeSteamShim && !current.isSteamShimInstalled {
            try await installSteamShim(
                progressBase: 0.65,
                progressSpan: 0.15,
                onProgress: onProgress,
                onLog: onLog
            )
            current = inspect()
        }

        if !current.isPrefixInitialized {
            try await initializePrefix(
                inspection: current,
                enableRetinaMode: enableRetinaMode,
                progressBase: 0.80,
                progressSpan: 0.20,
                onProgress: onProgress,
                onLog: onLog
            )
        } else {
            try? WineRegistryManager.applyPrefixSettings(
                enableRetinaMode: enableRetinaMode,
                windowsVersion: "win11",
                toPrefix: prefixURL
            )
        }

        let finalInspection = inspect()
        onProgress(
            RuntimeSetupProgress(
                fractionCompleted: 1.0,
                title: "Runtime Ready",
                detail: "\(finalInspection.shortWineLabel) · DXMT configured"
            )
        )
        return finalInspection
    }

    public func installRosetta(
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) async throws {
        onLog(.command, "softwareupdate --install-rosetta --agree-to-license")
        let result = try await runner.run(
            executableURL: URL(fileURLWithPath: "/usr/sbin/softwareupdate"),
            arguments: ["--install-rosetta", "--agree-to-license"],
            currentDirectoryURL: nil
        ) { line in
            onLog(.info, line)
        }
        guard result.exitCode == 0 else {
            throw CommandError.nonZeroExit(
                executable: "softwareupdate",
                exitCode: result.exitCode,
                tailOutput: tail(result.output)
            )
        }
    }

    public func resetPrefix() throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: prefixURL.path) {
            try fileManager.removeItem(at: prefixURL)
        }
    }

    public func resetRuntime() throws {
        let fileManager = FileManager.default
        for url in [runtimeRoot, prefixURL, cacheDirectory] {
            if fileManager.fileExists(atPath: url.path) {
                try fileManager.removeItem(at: url)
            }
        }
    }

    private func installWineEngine(
        progressBase: Double,
        progressSpan: Double,
        onProgress: @escaping @Sendable (RuntimeSetupProgress) -> Void,
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) async throws {
        let archiveURL = cacheDirectory.appendingPathComponent(engineArtifact.name)
        onLog(.info, "Downloading \(engineArtifact.name) (SHA-256 verified)…")
        onProgress(
            RuntimeSetupProgress(
                fractionCompleted: progressBase,
                title: "Downloading Wine 11 + DXMT",
                detail: "Connecting to GitHub Releases…"
            )
        )

        _ = try await downloader.download(artifact: engineArtifact, to: archiveURL) { progress in
            onProgress(
                RuntimeSetupProgress(
                    fractionCompleted: progressBase + progress.fractionCompleted * progressSpan
                        * 0.8,
                    title: "Downloading Wine 11 + DXMT",
                    detail: progress.formattedSummary
                )
            )
        }

        let fileManager = FileManager.default
        let stagingDir = fileManager.temporaryDirectory.appendingPathComponent(
            "petitmac-wine-\(UUID().uuidString)",
            isDirectory: true
        )
        try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: stagingDir) }

        onProgress(
            RuntimeSetupProgress(
                fractionCompleted: progressBase + progressSpan * 0.85,
                title: "Extracting Wine 11 + DXMT",
                detail: "Unpacking wswine.bundle…"
            )
        )
        onLog(.command, "tar -xJf \(archiveURL.lastPathComponent)")

        let result = try await runner.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/tar"),
            arguments: ["-xJf", archiveURL.path, "-C", stagingDir.path],
            currentDirectoryURL: nil
        ) { line in
            onLog(.info, line)
        }
        guard result.exitCode == 0 else {
            throw CommandError.nonZeroExit(
                executable: "tar",
                exitCode: result.exitCode,
                tailOutput: tail(result.output)
            )
        }

        let extractedBundle = stagingDir.appendingPathComponent("wswine.bundle", isDirectory: true)
        guard findWineBinary(in: extractedBundle) != nil else {
            throw RuntimeManagerError.wineBinaryMissing
        }

        let destinationBundle = runtimeRoot.appendingPathComponent(
            "wswine.bundle", isDirectory: true)
        try Self.replaceDirectorySafely(at: destinationBundle, with: extractedBundle)
        onLog(.info, "Installed Wine \(engineArtifact.version) + DXMT runtime.")
    }

    private func installSteamShim(
        progressBase: Double,
        progressSpan: Double,
        onProgress: @escaping @Sendable (RuntimeSetupProgress) -> Void,
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) async throws {
        let archiveURL = cacheDirectory.appendingPathComponent(steamShimArtifact.name)
        onLog(
            .info,
            "Downloading compatibility shim (\(steamShimArtifact.version), SHA-256 verified)…")
        onProgress(
            RuntimeSetupProgress(
                fractionCompleted: progressBase,
                title: "Installing Compatibility Layer",
                detail: "Downloading verified Proton launcher shim…"
            )
        )

        _ = try await downloader.download(artifact: steamShimArtifact, to: archiveURL) { progress in
            onProgress(
                RuntimeSetupProgress(
                    fractionCompleted: progressBase + progress.fractionCompleted * progressSpan
                        * 0.7,
                    title: "Installing Compatibility Layer",
                    detail: progress.formattedSummary
                )
            )
        }

        let fileManager = FileManager.default
        let stagingDir = fileManager.temporaryDirectory.appendingPathComponent(
            "petitmac-shim-\(UUID().uuidString)",
            isDirectory: true
        )
        try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: stagingDir) }

        onLog(.command, "ditto -xk \(archiveURL.lastPathComponent)")
        let result = try await runner.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/ditto"),
            arguments: ["-xk", archiveURL.path, stagingDir.path],
            currentDirectoryURL: nil
        ) { line in
            onLog(.info, line)
        }
        guard result.exitCode == 0 else {
            throw CommandError.nonZeroExit(
                executable: "ditto",
                exitCode: result.exitCode,
                tailOutput: tail(result.output)
            )
        }

        guard findSteam64Executable(in: stagingDir) != nil else {
            throw RuntimeManagerError.steamShimMissing
        }

        let destination = runtimeRoot.appendingPathComponent("steam-shim", isDirectory: true)
        try Self.replaceDirectorySafely(at: destination, with: stagingDir)
        onLog(.info, "Installed Proton compatibility shim (\(steamShimArtifact.version)).")
    }

    private func initializePrefix(
        inspection: RuntimeInspection,
        enableRetinaMode: Bool,
        progressBase: Double,
        progressSpan: Double,
        onProgress: @escaping @Sendable (RuntimeSetupProgress) -> Void,
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) async throws {
        guard let wineBinary = inspection.wineBinaryURL else {
            throw RuntimeManagerError.wineBinaryMissing
        }

        try FileManager.default.createDirectory(at: prefixURL, withIntermediateDirectories: true)

        onProgress(
            RuntimeSetupProgress(
                fractionCompleted: progressBase + progressSpan * 0.25,
                title: "Initializing Wine Prefix",
                detail: "Creating isolated Windows 11 environment…"
            )
        )
        onLog(.command, "wineboot -u (WINEPREFIX=\(prefixURL.lastPathComponent))")

        var env: [String: String] = [
            "WINEPREFIX": prefixURL.path,
            "WINEDLLOVERRIDES": "mscoree,mshtml=",
            "WINEDEBUG": "-all",
        ]
        if let wineserver = inspection.wineserverURL {
            env["WINESERVER"] = wineserver.path
        }

        let result = try await runner.run(
            executableURL: wineBinary,
            arguments: ["wineboot", "-u"],
            currentDirectoryURL: prefixURL,
            environment: env
        ) { line in
            onLog(.info, line)
        }

        guard result.exitCode == 0 else {
            throw CommandError.nonZeroExit(
                executable: "wineboot",
                exitCode: result.exitCode,
                tailOutput: tail(result.output)
            )
        }

        if let wineserver = inspection.wineserverURL {
            _ = try? await runner.run(
                executableURL: wineserver,
                arguments: ["-w"],
                currentDirectoryURL: prefixURL,
                environment: env,
                onOutputLine: nil
            )
        }

        try? WineRegistryManager.applyPrefixSettings(
            enableRetinaMode: enableRetinaMode,
            windowsVersion: "win11",
            toPrefix: prefixURL
        )

        onLog(
            .info, "Isolated Windows 11 prefix ready (Retina: \(enableRetinaMode ? "on" : "off")).")
    }

    private func findWineBinary(in bundleURL: URL) -> URL? {
        let candidates = [
            bundleURL.appendingPathComponent("bin/wine"),
            bundleURL.appendingPathComponent("bin/wine64"),
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    private func findWineserverBinary(in bundleURL: URL) -> URL? {
        let url = bundleURL.appendingPathComponent("bin/wineserver")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    private func findSteam64Executable(in directory: URL) -> URL? {
        let fileManager = FileManager.default
        let direct = directory.appendingPathComponent("steam64.exe")
        if fileManager.fileExists(atPath: direct.path) {
            return direct
        }
        guard
            let enumerator = fileManager.enumerator(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
        else {
            return nil
        }
        while let item = enumerator.nextObject() as? URL {
            if item.lastPathComponent.lowercased() == "steam64.exe" {
                return item
            }
        }
        return nil
    }

    private static func replaceDirectorySafely(at destinationURL: URL, with sourceURL: URL) throws {
        let fileManager = FileManager.default
        let hadExisting = fileManager.fileExists(atPath: destinationURL.path)
        let backupURL = destinationURL.deletingLastPathComponent().appendingPathComponent(
            ".\(destinationURL.lastPathComponent).backup-\(UUID().uuidString)",
            isDirectory: true
        )

        if hadExisting {
            try fileManager.moveItem(at: destinationURL, to: backupURL)
        }

        do {
            try fileManager.moveItem(at: sourceURL, to: destinationURL)
            if hadExisting {
                try? fileManager.removeItem(at: backupURL)
            }
        } catch {
            if hadExisting, fileManager.fileExists(atPath: backupURL.path) {
                try? fileManager.removeItem(at: destinationURL)
                try? fileManager.moveItem(at: backupURL, to: destinationURL)
            }
            throw error
        }
    }

    private func tail(_ output: String) -> String {
        output.split(separator: "\n").suffix(3).joined(separator: " | ")
    }
}

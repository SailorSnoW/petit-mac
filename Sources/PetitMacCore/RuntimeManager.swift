import Foundation

public struct RuntimeInspection: Equatable, Sendable {
    public let runtimeRoot: URL
    public let prefixURL: URL
    public let wineBundleURL: URL
    public let wineBinaryURL: URL?
    public let wineserverURL: URL?
    public let frameworksURL: URL?
    public let dxmtWineURL: URL?
    public let wineVersion: String?
    public let dxmtVersion: String?
    public let templateVersion: String?
    public let isPrefixInitialized: Bool
    public let steamShimURL: URL?
    public let steamShimVersion: String?

    public init(
        runtimeRoot: URL,
        prefixURL: URL,
        wineBundleURL: URL,
        wineBinaryURL: URL?,
        wineserverURL: URL?,
        frameworksURL: URL? = nil,
        dxmtWineURL: URL? = nil,
        wineVersion: String?,
        dxmtVersion: String? = nil,
        templateVersion: String? = nil,
        isPrefixInitialized: Bool,
        steamShimURL: URL?,
        steamShimVersion: String? = nil
    ) {
        self.runtimeRoot = runtimeRoot
        self.prefixURL = prefixURL
        self.wineBundleURL = wineBundleURL
        self.wineBinaryURL = wineBinaryURL
        self.wineserverURL = wineserverURL
        self.frameworksURL = frameworksURL
        self.dxmtWineURL = dxmtWineURL
        self.wineVersion = wineVersion
        self.dxmtVersion = dxmtVersion
        self.templateVersion = templateVersion
        self.isPrefixInitialized = isPrefixInitialized
        self.steamShimURL = steamShimURL
        self.steamShimVersion = steamShimVersion
    }

    public var isWineInstalled: Bool {
        wineBinaryURL != nil && wineserverURL != nil
    }

    public var areFrameworksInstalled: Bool {
        frameworksURL != nil
    }

    public var isDXMTInstalled: Bool {
        dxmtWineURL != nil
    }

    public var isRuntimeLibrariesInstalled: Bool {
        areFrameworksInstalled && isDXMTInstalled
    }

    public var isSteamShimInstalled: Bool {
        steamShimURL != nil
    }

    public var isReadyForDirectLaunch: Bool {
        isWineInstalled && isRuntimeLibrariesInstalled && isPrefixInitialized
    }

    public var shortWineLabel: String {
        WineVersionParser.shortLabel(for: wineVersion)
    }

    public var dyldFallbackLibraryPath: String {
        var paths: [String] = [
            wineBundleURL.appendingPathComponent("lib", isDirectory: true).path,
            wineBundleURL.appendingPathComponent("lib64", isDirectory: true).path,
        ]
        if let frameworksURL {
            paths.append(frameworksURL.path)
            paths.append(
                frameworksURL
                    .appendingPathComponent("GStreamer.framework/Libraries", isDirectory: true)
                    .path
            )
        }
        paths.append(contentsOf: ["/usr/lib", "/usr/libexec", "/usr/lib/system"])
        return paths.joined(separator: ":")
    }

    public func baseWineEnvironment(includeDXMT: Bool = true) -> [String: String] {
        let wineBinDir = wineBundleURL.appendingPathComponent("bin", isDirectory: true).path
        var env: [String: String] = [
            "WINEPREFIX": prefixURL.path,
            "WINEDEBUG": "-all",
            "SikarugirAppWine11": "1",
            "CX_ROOT": wineBundleURL.path,
            "CX_FWD_COMPAT_GL_CTX": "1",
            "DXMT_ALLOW_CROSS_PROCESS_SWAPCHAIN": "1",
            "ROSETTA_ADVERTISE_AVX": "1",
            "WINEBOOT_HIDE_DIALOG": "1",
            "PATH": "\(wineBinDir):/usr/bin:/bin:/usr/sbin:/sbin",
            "DYLD_FALLBACK_LIBRARY_PATH": dyldFallbackLibraryPath,
        ]
        if let wineserverURL {
            env["WINESERVER"] = wineserverURL.path
        }
        if let frameworksURL {
            let gstPlugins = frameworksURL.appendingPathComponent(
                "GStreamer.framework/Libraries/gstreamer-1.0",
                isDirectory: true
            )
            env["GST_PLUGIN_PATH"] = gstPlugins.path
        }
        if includeDXMT, let dxmtWineURL {
            env["WINEDLLPATH_DXMT"] = dxmtWineURL.path
            env["WINEDLLPATH_PREPEND"] = dxmtWineURL.path
        }
        return env
    }

    public func wineserverEnvironment() -> [String: String] {
        [
            "WINEPREFIX": prefixURL.path,
            "SikarugirAppWine11": "1",
            "DYLD_FALLBACK_LIBRARY_PATH": dyldFallbackLibraryPath,
        ]
    }

    public func needsEngineUpgrade(pinnedVersion: String) -> Bool {
        guard isWineInstalled, let wineVersion else { return false }
        return WineVersionParser.isVersion(wineVersion, olderThan: pinnedVersion)
    }

    public func needsTemplateUpgrade(pinnedVersion: String) -> Bool {
        guard isRuntimeLibrariesInstalled, let templateVersion else { return false }
        return WineVersionParser.isVersion(templateVersion, olderThan: pinnedVersion)
    }

    public func needsSteamShimUpgrade(pinnedVersion: String) -> Bool {
        guard isSteamShimInstalled, let steamShimVersion else { return false }
        return steamShimVersion != pinnedVersion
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
    case runtimeLibrariesMissing
    case steamShimMissing

    public var errorDescription: String? {
        switch self {
        case .wineBinaryMissing:
            "Wine executable could not be found inside the extracted runtime bundle."
        case .runtimeLibrariesMissing:
            "Required Wine runtime libraries (libinotify, GStreamer, or DXMT) could not be found inside the extracted template archive."
        case .steamShimMissing:
            "steam64.exe could not be found inside the extracted compatibility shim archive."
        }
    }
}

public struct RuntimeManager: Sendable {
    public let engineArtifact: UpstreamArtifact
    public let templateArtifact: UpstreamArtifact
    public let steamShimArtifact: UpstreamArtifact
    public let runtimeRoot: URL
    public let prefixURL: URL
    public let cacheDirectory: URL

    private let downloader: any ArtifactDownloading
    private let templateResolver: any TemplateArtifactResolving
    private let runner: any CommandRunning

    public init(
        engineArtifact: UpstreamArtifact = LauncherConfiguration.pinnedEngine,
        templateArtifact: UpstreamArtifact = LauncherConfiguration.pinnedTemplate,
        steamShimArtifact: UpstreamArtifact = LauncherConfiguration.pinnedSteamShim,
        runtimeRoot: URL = LauncherConfiguration.runtimeDirectoryURL(),
        prefixURL: URL = LauncherConfiguration.winePrefixURL(),
        cacheDirectory: URL = LauncherConfiguration.cacheDirectoryURL(),
        downloader: any ArtifactDownloading = URLSessionArtifactDownloader(),
        templateResolver: any TemplateArtifactResolving = GitHubTemplateArtifactResolver(),
        runner: any CommandRunning = ProcessCommandRunner()
    ) {
        self.engineArtifact = engineArtifact
        self.templateArtifact = templateArtifact
        self.steamShimArtifact = steamShimArtifact
        self.runtimeRoot = runtimeRoot
        self.prefixURL = prefixURL
        self.cacheDirectory = cacheDirectory
        self.downloader = downloader
        self.templateResolver = templateResolver
        self.runner = runner
    }

    public func inspect() -> RuntimeInspection {
        let fileManager = FileManager.default
        let wineBundle = runtimeRoot.appendingPathComponent("wswine.bundle", isDirectory: true)
        let wineBin = findWineBinary(in: wineBundle)
        let wineserver = findWineserverBinary(in: wineBundle)
        let frameworksDir = findFrameworksDirectory(in: runtimeRoot)
        let dxmtWineDir = findDXMTWineDirectory(in: runtimeRoot)

        let wineVersion = Self.readFirstLine(at: wineBundle.appendingPathComponent("version"))
        let dxmtVersion = Self.readFirstLine(at: runtimeRoot.appendingPathComponent("dxmt/version"))
        let templateVersion = Self.readFirstLine(
            at: runtimeRoot.appendingPathComponent("template-version")
        )

        let systemReg = prefixURL.appendingPathComponent("system.reg")
        let isPrefixInit = fileManager.fileExists(atPath: systemReg.path)

        let steamShimDir = runtimeRoot.appendingPathComponent("steam-shim", isDirectory: true)
        let steamShimURL = findSteam64Executable(in: steamShimDir)
        let steamShimVersion = Self.readFirstLine(
            at: steamShimDir.appendingPathComponent("version")
        )

        return RuntimeInspection(
            runtimeRoot: runtimeRoot,
            prefixURL: prefixURL,
            wineBundleURL: wineBundle,
            wineBinaryURL: wineBin,
            wineserverURL: wineserver,
            frameworksURL: frameworksDir,
            dxmtWineURL: dxmtWineDir,
            wineVersion: wineVersion,
            dxmtVersion: dxmtVersion,
            templateVersion: templateVersion,
            isPrefixInitialized: isPrefixInit,
            steamShimURL: steamShimURL,
            steamShimVersion: steamShimVersion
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
                progressSpan: 0.45,
                onProgress: onProgress,
                onLog: onLog
            )
            current = inspect()
        }

        if !current.isRuntimeLibrariesInstalled
            || current.needsTemplateUpgrade(pinnedVersion: templateArtifact.version)
        {
            try await installRuntimeLibraries(
                progressBase: 0.45,
                progressSpan: 0.30,
                onProgress: onProgress,
                onLog: onLog
            )
            current = inspect()
        }

        if includeSteamShim
            && (!current.isSteamShimInstalled
                || current.needsSteamShimUpgrade(pinnedVersion: steamShimArtifact.version))
        {
            try await installSteamShim(
                progressBase: 0.75,
                progressSpan: 0.10,
                onProgress: onProgress,
                onLog: onLog
            )
            current = inspect()
        }

        if !current.isPrefixInitialized {
            try await initializePrefix(
                inspection: current,
                enableRetinaMode: enableRetinaMode,
                progressBase: 0.85,
                progressSpan: 0.15,
                onProgress: onProgress,
                onLog: onLog
            )
        } else {
            do {
                try WineRegistryManager.applyPrefixSettings(
                    enableRetinaMode: enableRetinaMode,
                    windowsVersion: "win11",
                    toPrefix: prefixURL
                )
            } catch {
                onLog(
                    .warning,
                    "Could not update Wine prefix settings: \(error.localizedDescription)"
                )
            }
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
                tailOutput: result.tailOutput()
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
        let stagingDir = runtimeRoot.appendingPathComponent(
            ".staging-wine-\(UUID().uuidString)",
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
                tailOutput: result.tailOutput()
            )
        }

        let extractedBundle = stagingDir.appendingPathComponent("wswine.bundle", isDirectory: true)
        guard findWineBinary(in: extractedBundle) != nil else {
            throw RuntimeManagerError.wineBinaryMissing
        }

        let destinationBundle = runtimeRoot.appendingPathComponent(
            "wswine.bundle", isDirectory: true)
        try Self.replaceDirectorySafely(at: destinationBundle, with: extractedBundle)
        onLog(.info, "Installed Wine \(engineArtifact.version) runtime.")
    }

    private func installRuntimeLibraries(
        progressBase: Double,
        progressSpan: Double,
        onProgress: @escaping @Sendable (RuntimeSetupProgress) -> Void,
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) async throws {
        var activeTemplate = templateArtifact
        var archiveURL = cacheDirectory.appendingPathComponent(activeTemplate.name)
        let emitDownloadProgress: @Sendable (DownloadProgress) -> Void = { progress in
            onProgress(
                RuntimeSetupProgress(
                    fractionCompleted: progressBase + progress.fractionCompleted * progressSpan
                        * 0.75,
                    title: "Downloading DXMT & Runtime Libraries",
                    detail: progress.formattedSummary
                )
            )
        }

        onLog(.info, "Downloading \(activeTemplate.name) (SHA-256 verified)…")
        onProgress(
            RuntimeSetupProgress(
                fractionCompleted: progressBase,
                title: "Downloading DXMT & Runtime Libraries",
                detail: "Connecting to GitHub Releases…"
            )
        )

        do {
            _ = try await downloader.download(
                artifact: activeTemplate,
                to: archiveURL,
                onProgress: emitDownloadProgress
            )
        } catch DownloadError.invalidHTTPResponse(statusCode: 404) {
            onLog(
                .warning,
                "\(activeTemplate.name) is no longer hosted upstream (HTTP 404). Checking latest Sikarugir Template release…"
            )
            onProgress(
                RuntimeSetupProgress(
                    fractionCompleted: progressBase,
                    title: "Downloading DXMT & Runtime Libraries",
                    detail: "Resolving latest Template release on GitHub…"
                )
            )
            let resolved = try await templateResolver.resolveLatestTemplate(
                minimumVersion: activeTemplate.version
            )
            guard resolved.url != activeTemplate.url else {
                throw DownloadError.invalidHTTPResponse(statusCode: 404)
            }
            activeTemplate = resolved
            archiveURL = cacheDirectory.appendingPathComponent(activeTemplate.name)
            onLog(
                .info,
                "Downloading \(activeTemplate.name) (SHA-256 verified via GitHub Releases)…"
            )
            _ = try await downloader.download(
                artifact: activeTemplate,
                to: archiveURL,
                onProgress: emitDownloadProgress
            )
        }

        let fileManager = FileManager.default
        let stagingDir = runtimeRoot.appendingPathComponent(
            ".staging-libs-\(UUID().uuidString)",
            isDirectory: true
        )
        try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: stagingDir) }

        let bundleName: String
        if activeTemplate.name.hasSuffix(".tar.xz") {
            bundleName = String(activeTemplate.name.dropLast(".tar.xz".count)) + ".app"
        } else {
            bundleName = "Template-\(activeTemplate.version).app"
        }

        let frameworksArchivePath = "\(bundleName)/Contents/Frameworks"
        let dxmtArchivePath = "\(bundleName)/Contents/SharedSupport/renderer/dxmt"

        onProgress(
            RuntimeSetupProgress(
                fractionCompleted: progressBase + progressSpan * 0.85,
                title: "Extracting DXMT & Runtime Libraries",
                detail: "Unpacking libinotify, GStreamer, and DXMT…"
            )
        )
        onLog(.command, "tar -xJf \(archiveURL.lastPathComponent) (Frameworks + DXMT)")

        let result = try await runner.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/tar"),
            arguments: [
                "-xJf",
                archiveURL.path,
                "-C",
                stagingDir.path,
                frameworksArchivePath,
                dxmtArchivePath,
            ],
            currentDirectoryURL: nil
        ) { line in
            onLog(.info, line)
        }
        guard result.exitCode == 0 else {
            throw CommandError.nonZeroExit(
                executable: "tar",
                exitCode: result.exitCode,
                tailOutput: result.tailOutput()
            )
        }

        let extractedFrameworks = stagingDir.appendingPathComponent(
            frameworksArchivePath,
            isDirectory: true
        )
        let extractedDXMT = stagingDir.appendingPathComponent(
            dxmtArchivePath,
            isDirectory: true
        )
        guard
            hasRequiredFrameworks(at: extractedFrameworks),
            hasRequiredDXMT(at: extractedDXMT)
        else {
            throw RuntimeManagerError.runtimeLibrariesMissing
        }

        let destinationFrameworks = runtimeRoot.appendingPathComponent(
            "Frameworks",
            isDirectory: true
        )
        let destinationDXMT = runtimeRoot.appendingPathComponent(
            "dxmt",
            isDirectory: true
        )
        try Self.replaceDirectorySafely(at: destinationFrameworks, with: extractedFrameworks)
        try Self.replaceDirectorySafely(at: destinationDXMT, with: extractedDXMT)
        let templateVersionURL = runtimeRoot.appendingPathComponent("template-version")
        try? "\(activeTemplate.version)\n".write(
            to: templateVersionURL,
            atomically: true,
            encoding: .utf8
        )
        onLog(.info, "Installed DXMT and Wine runtime libraries (\(activeTemplate.version)).")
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
        let stagingDir = runtimeRoot.appendingPathComponent(
            ".staging-shim-\(UUID().uuidString)",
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
                tailOutput: result.tailOutput()
            )
        }

        guard findSteam64Executable(in: stagingDir) != nil else {
            throw RuntimeManagerError.steamShimMissing
        }

        let destination = runtimeRoot.appendingPathComponent("steam-shim", isDirectory: true)
        try Self.replaceDirectorySafely(at: destination, with: stagingDir)
        let shimVersionURL = destination.appendingPathComponent("version")
        try? "\(steamShimArtifact.version)\n".write(
            to: shimVersionURL,
            atomically: true,
            encoding: .utf8
        )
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

        var env = inspection.baseWineEnvironment(includeDXMT: true)
        env["WINEDLLOVERRIDES"] = "mscoree,mshtml="
        env["WINEMSYNC"] = "1"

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
                tailOutput: result.tailOutput()
            )
        }

        if let wineserver = inspection.wineserverURL {
            _ = try? await runner.run(
                executableURL: wineserver,
                arguments: ["-w"],
                currentDirectoryURL: prefixURL,
                environment: inspection.wineserverEnvironment(),
                onOutputLine: nil
            )
        }

        do {
            try WineRegistryManager.applyPrefixSettings(
                enableRetinaMode: enableRetinaMode,
                windowsVersion: "win11",
                toPrefix: prefixURL
            )
        } catch {
            onLog(
                .warning,
                "Could not apply Wine prefix settings: \(error.localizedDescription)"
            )
        }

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

    private func findFrameworksDirectory(in root: URL) -> URL? {
        let url = root.appendingPathComponent("Frameworks", isDirectory: true)
        return hasRequiredFrameworks(at: url) ? url : nil
    }

    private func hasRequiredFrameworks(at frameworksURL: URL) -> Bool {
        let fileManager = FileManager.default
        let libinotify = frameworksURL.appendingPathComponent("libinotify.0.dylib")
        return fileManager.fileExists(atPath: libinotify.path)
    }

    private func findDXMTWineDirectory(in root: URL) -> URL? {
        let dxmtRoot = root.appendingPathComponent("dxmt", isDirectory: true)
        guard hasRequiredDXMT(at: dxmtRoot) else { return nil }
        return dxmtRoot.appendingPathComponent("wine", isDirectory: true)
    }

    private func hasRequiredDXMT(at dxmtRoot: URL) -> Bool {
        let winemetal = dxmtRoot.appendingPathComponent("wine/x86_64-unix/winemetal.so")
        return FileManager.default.fileExists(atPath: winemetal.path)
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

    private static func readFirstLine(at url: URL) -> String? {
        (try? String(contentsOf: url, encoding: .utf8))?
            .split(separator: "\n")
            .first
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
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
}

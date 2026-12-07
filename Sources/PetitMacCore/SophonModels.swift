import Foundation

public enum VoiceLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case english = "en-us"
    case japanese = "ja-jp"
    case chinese = "zh-cn"
    case korean = "ko-kr"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .english:
            "English"
        case .japanese:
            "Japanese"
        case .chinese:
            "Chinese"
        case .korean:
            "Korean"
        }
    }
}

public enum FrameRateLimit: Int, Codable, CaseIterable, Identifiable, Sendable {
    case unlimited = 0
    case fps30 = 30
    case fps60 = 60
    case fps90 = 90
    case fps120 = 120

    public var id: Int { rawValue }

    public var displayLabel: String {
        switch self {
        case .unlimited:
            "Off"
        default:
            "\(rawValue)"
        }
    }
}

public struct SophonManifestDescriptor: Codable, Equatable, Sendable {
    public let categoryID: String
    public let matchingField: String
    public let manifestID: String
    public let manifestMD5: String
    public let manifestCompressedSize: Int64
    public let manifestUncompressedSize: Int64
    public let manifestURLPrefix: String
    public let chunkURLPrefix: String
    public let isManifestCompressed: Bool
    public let isChunkCompressed: Bool
    public let compressedTotalBytes: Int64
    public let uncompressedTotalBytes: Int64
    public let fileCount: Int
    public let chunkCount: Int

    public init(
        categoryID: String,
        matchingField: String,
        manifestID: String,
        manifestMD5: String,
        manifestCompressedSize: Int64,
        manifestUncompressedSize: Int64,
        manifestURLPrefix: String,
        chunkURLPrefix: String,
        isManifestCompressed: Bool,
        isChunkCompressed: Bool,
        compressedTotalBytes: Int64,
        uncompressedTotalBytes: Int64,
        fileCount: Int,
        chunkCount: Int
    ) {
        self.categoryID = categoryID
        self.matchingField = matchingField
        self.manifestID = manifestID
        self.manifestMD5 = manifestMD5
        self.manifestCompressedSize = manifestCompressedSize
        self.manifestUncompressedSize = manifestUncompressedSize
        self.manifestURLPrefix = manifestURLPrefix
        self.chunkURLPrefix = chunkURLPrefix
        self.isManifestCompressed = isManifestCompressed
        self.isChunkCompressed = isChunkCompressed
        self.compressedTotalBytes = compressedTotalBytes
        self.uncompressedTotalBytes = uncompressedTotalBytes
        self.fileCount = fileCount
        self.chunkCount = chunkCount
    }

    public var manifestDownloadURL: URL? {
        guard Self.isSafeAssetIdentifier(manifestID) else { return nil }
        let base = manifestURLPrefix.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: "\(base)/\(manifestID)")
    }

    public func chunkDownloadURL(for chunkID: String) -> URL? {
        guard Self.isSafeAssetIdentifier(chunkID) else { return nil }
        let base = chunkURLPrefix.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: "\(base)/\(chunkID)")
    }

    private static func isSafeAssetIdentifier(_ identifier: String) -> Bool {
        guard !identifier.isEmpty, identifier != ".", identifier != ".." else {
            return false
        }
        return !identifier.contains { char in
            char == "/" || char == "\\" || char == "?" || char == "#" || char == "@"
                || char.isWhitespace || char == "\0"
        }
    }
}

public struct SophonBuild: Codable, Equatable, Sendable {
    public let buildID: String
    public let tag: String
    public let manifests: [SophonManifestDescriptor]

    public init(buildID: String, tag: String, manifests: [SophonManifestDescriptor]) {
        self.buildID = buildID
        self.tag = tag
        self.manifests = manifests
    }

    public var gameManifest: SophonManifestDescriptor? {
        manifests.first(where: { $0.matchingField == "game" })
    }

    public func voiceManifest(for language: VoiceLanguage) -> SophonManifestDescriptor? {
        manifests.first(where: { $0.matchingField.lowercased() == language.rawValue })
    }

    public func selectedManifests(voices: [VoiceLanguage]) -> [SophonManifestDescriptor] {
        var result: [SophonManifestDescriptor] = []
        if let game = gameManifest {
            result.append(game)
        }
        for voice in voices {
            if let descriptor = voiceManifest(for: voice) {
                result.append(descriptor)
            }
        }
        return result
    }

    public func downloadEstimate(voices: [VoiceLanguage]) -> (
        downloadBytes: Int64, diskBytes: Int64
    ) {
        let selected = selectedManifests(voices: voices)
        let download = selected.reduce(Int64(0)) { $0 + $1.compressedTotalBytes }
        let disk = selected.reduce(Int64(0)) { $0 + $1.uncompressedTotalBytes }
        return (download, disk)
    }
}

public struct SophonChunkRef: Equatable, Hashable, Sendable {
    public let id: String
    public let decodedMD5: String
    public let fileOffset: Int64
    public let compressedSize: Int64
    public let decodedSize: Int64
    public let compressedMD5: String?

    public init(
        id: String,
        decodedMD5: String,
        fileOffset: Int64,
        compressedSize: Int64,
        decodedSize: Int64,
        compressedMD5: String? = nil
    ) {
        self.id = id
        self.decodedMD5 = decodedMD5
        self.fileOffset = fileOffset
        self.compressedSize = compressedSize
        self.decodedSize = decodedSize
        self.compressedMD5 = compressedMD5
    }
}

public struct SophonFileEntry: Equatable, Hashable, Sendable {
    public let relativePath: String
    public let size: Int64
    public let md5: String
    public let chunks: [SophonChunkRef]

    public init(relativePath: String, size: Int64, md5: String, chunks: [SophonChunkRef]) {
        self.relativePath = relativePath
        self.size = size
        self.md5 = md5
        self.chunks = chunks
    }
}

public struct SophonManifest: Equatable, Sendable {
    public let files: [SophonFileEntry]

    public init(files: [SophonFileEntry]) {
        self.files = files
    }

    public static func decode(protobuf data: Data) throws -> SophonManifest {
        var reader = ProtobufWireReader(data)
        var files: [SophonFileEntry] = []

        while let field = try reader.nextField() {
            guard field.number == 1 else { continue }
            let entryData = try field.data()
            if let file = try decodeFileEntry(entryData) {
                files.append(file)
            }
        }
        return SophonManifest(files: files)
    }

    private static func decodeFileEntry(_ data: Data) throws -> SophonFileEntry? {
        var reader = ProtobufWireReader(data)
        var path: String?
        var type: UInt64 = 0
        var size: Int64 = 0
        var md5: String?
        var chunks: [SophonChunkRef] = []

        while let field = try reader.nextField() {
            switch field.number {
            case 1:
                path = try field.string()
            case 2:
                let chunkData = try field.data()
                chunks.append(try decodeChunkRef(chunkData))
            case 3:
                type = try field.uint64()
            case 4:
                size = try field.int64()
            case 5:
                md5 = try field.string().lowercased()
            default:
                break
            }
        }

        // Type 64 entries represent directories created implicitly from file paths.
        if type == 64 { return nil }
        guard type == 0, let rawPath = path, let md5, size >= 0 else {
            return nil
        }

        let safePath = try sanitizeRelativePath(rawPath)
        chunks.sort { $0.fileOffset < $1.fileOffset }
        return SophonFileEntry(relativePath: safePath, size: size, md5: md5, chunks: chunks)
    }

    private static func decodeChunkRef(_ data: Data) throws -> SophonChunkRef {
        var reader = ProtobufWireReader(data)
        var id: String?
        var decodedMD5: String?
        var offset: Int64 = 0
        var compressedSize: Int64 = 0
        var decodedSize: Int64 = 0
        var compressedMD5: String?

        while let field = try reader.nextField() {
            switch field.number {
            case 1:
                id = try field.string()
            case 2:
                decodedMD5 = try field.string().lowercased()
            case 3:
                offset = try field.int64()
            case 4:
                compressedSize = try field.int64()
            case 5:
                decodedSize = try field.int64()
            case 7:
                compressedMD5 = try field.string().lowercased()
            default:
                break
            }
        }

        guard let id, !id.isEmpty, let decodedMD5,
            offset >= 0, compressedSize >= 0, decodedSize >= 0
        else {
            throw ProtobufError.truncated
        }
        return SophonChunkRef(
            id: id,
            decodedMD5: decodedMD5,
            fileOffset: offset,
            compressedSize: compressedSize,
            decodedSize: decodedSize,
            compressedMD5: compressedMD5
        )
    }

    public static func sanitizeRelativePath(_ raw: String) throws -> String {
        let normalized = raw.replacingOccurrences(of: "\\", with: "/")
        guard !normalized.isEmpty, !normalized.hasPrefix("/"), !normalized.contains("\0") else {
            throw SophonError.unsafeRelativePath(raw)
        }
        let components = normalized.split(separator: "/", omittingEmptySubsequences: false)
        for component in components {
            if component.isEmpty || component == "." || component == ".." {
                throw SophonError.unsafeRelativePath(raw)
            }
        }
        return components.joined(separator: "/")
    }
}

public enum SophonError: LocalizedError, Equatable {
    case invalidBuildResponse(String)
    case unsafeURL(String)
    case unsafeRelativePath(String)
    case checksumMismatch(file: String)
    case missingManifest(String)

    public var errorDescription: String? {
        switch self {
        case .invalidBuildResponse(let detail):
            "Could not fetch Petit Planet build metadata: \(detail)"
        case .unsafeURL(let url):
            "Blocked untrusted download URL: \(url)"
        case .unsafeRelativePath(let path):
            "Blocked unsafe relative path in manifest: \(path)"
        case .checksumMismatch(let file):
            "Integrity verification failed for \(file)."
        case .missingManifest(let category):
            "Required game manifest missing: \(category)."
        }
    }
}

public enum SophonOperationPhase: String, Equatable, Sendable {
    case fetchingMetadata
    case verifying
    case downloading
    case completed

    public var displayLabel: String {
        switch self {
        case .fetchingMetadata:
            "Fetching manifest"
        case .verifying:
            "Verifying files"
        case .downloading:
            "Downloading"
        case .completed:
            "Completed"
        }
    }
}

public struct SophonProgress: Equatable, Sendable {
    public let phase: SophonOperationPhase
    public let completedBytes: Int64
    public let totalBytes: Int64
    public let bytesPerSecond: Double
    public let completedFiles: Int
    public let totalFiles: Int
    public let currentFile: String?

    public init(
        phase: SophonOperationPhase,
        completedBytes: Int64,
        totalBytes: Int64,
        bytesPerSecond: Double = 0,
        completedFiles: Int = 0,
        totalFiles: Int = 0,
        currentFile: String? = nil
    ) {
        self.phase = phase
        self.completedBytes = completedBytes
        self.totalBytes = totalBytes
        self.bytesPerSecond = bytesPerSecond
        self.completedFiles = completedFiles
        self.totalFiles = totalFiles
        self.currentFile = currentFile
    }

    public var fractionCompleted: Double {
        guard totalBytes > 0 else {
            guard totalFiles > 0 else { return 0 }
            return min(max(Double(completedFiles) / Double(totalFiles), 0), 1)
        }
        return min(max(Double(completedBytes) / Double(totalBytes), 0), 1)
    }

    public var remainingSeconds: TimeInterval? {
        guard bytesPerSecond > 10_000, totalBytes > completedBytes else { return nil }
        return Double(totalBytes - completedBytes) / bytesPerSecond
    }

    public var formattedETA: String? {
        guard let remainingSeconds else { return nil }
        let seconds = Int(remainingSeconds.rounded())
        if seconds < 60 {
            return "\(max(seconds, 1))s left"
        }
        let minutes = seconds / 60
        if minutes < 60 {
            return "\(minutes) min left"
        }
        let hours = minutes / 60
        let remMinutes = minutes % 60
        return "\(hours)h \(remMinutes)m left"
    }

    public var formattedHeadline: String {
        let percent = Int((fractionCompleted * 100).rounded())
        if let eta = formattedETA, phase == .downloading {
            return "\(phase.displayLabel) \(percent)% · \(eta)"
        }
        if totalBytes > 0 || totalFiles > 0 {
            return "\(phase.displayLabel) \(percent)%"
        }
        return "\(phase.displayLabel)…"
    }

    public var formattedDetail: String {
        let received = ByteCountFormatter.string(fromByteCount: completedBytes, countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
        if bytesPerSecond > 1024 {
            let speed = ByteCountFormatter.string(
                fromByteCount: Int64(bytesPerSecond),
                countStyle: .file
            )
            return "\(received) / \(total) · \(speed)/s"
        }
        if totalBytes > 0 {
            return "\(received) / \(total)"
        }
        return "\(completedFiles) / \(totalFiles) files"
    }
}

public enum GameInstallStatus: String, Codable, Equatable, Sendable {
    case notInstalled
    case installing
    case paused
    case installed
}

public struct GameInstallRecord: Codable, Equatable, Sendable {
    public var installDirectoryPath: String
    public var installedVersion: String?
    public var installedBuildID: String?
    public var selectedVoices: [VoiceLanguage]
    public var status: GameInstallStatus
    public var totalPlaySeconds: TimeInterval
    public var lastPlayedAt: Date?

    public init(
        installDirectoryPath: String,
        installedVersion: String? = nil,
        installedBuildID: String? = nil,
        selectedVoices: [VoiceLanguage] = [.english],
        status: GameInstallStatus = .notInstalled,
        totalPlaySeconds: TimeInterval = 0,
        lastPlayedAt: Date? = nil
    ) {
        self.installDirectoryPath = installDirectoryPath
        self.installedVersion = installedVersion
        self.installedBuildID = installedBuildID
        self.selectedVoices = selectedVoices
        self.status = status
        self.totalPlaySeconds = totalPlaySeconds
        self.lastPlayedAt = lastPlayedAt
    }

    public var installDirectoryURL: URL {
        URL(fileURLWithPath: installDirectoryPath, isDirectory: true)
    }

    public var executableURL: URL {
        installDirectoryURL.appendingPathComponent("PetitPlanet.exe")
    }

    public var hasExecutableOnDisk: Bool {
        FileManager.default.fileExists(atPath: executableURL.path)
    }

    public func reconciledWithDisk() -> GameInstallRecord {
        var reconciled = self
        if reconciled.status == .installing {
            // An interrupted installation is never complete, even if PetitPlanet.exe
            // was already written before the remaining game assets finished.
            reconciled.status = .paused
        } else if reconciled.status == .installed && !reconciled.hasExecutableOnDisk {
            reconciled.status = .notInstalled
        }
        return reconciled
    }

    public var formattedPlayTime: String? {
        let totalMinutes = Int(totalPlaySeconds / 60)
        guard totalMinutes > 0 else { return nil }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 && minutes > 0 {
            return "\(hours) hr \(minutes) min"
        }
        if hours > 0 {
            return "\(hours) hr"
        }
        return "\(minutes) min"
    }
}

public struct LauncherPreferences: Codable, Equatable, Sendable {
    public var enableMetalHUD: Bool
    public var enableMSync: Bool
    public var enableRetinaMode: Bool
    public var frameRateLimit: FrameRateLimit
    public var enableCompatibilityLayer: Bool

    public init(
        enableMetalHUD: Bool = false,
        enableMSync: Bool = true,
        enableRetinaMode: Bool = true,
        frameRateLimit: FrameRateLimit = .unlimited,
        enableCompatibilityLayer: Bool = true
    ) {
        self.enableMetalHUD = enableMetalHUD
        self.enableMSync = enableMSync
        self.enableRetinaMode = enableRetinaMode
        self.frameRateLimit = frameRateLimit
        self.enableCompatibilityLayer = enableCompatibilityLayer
    }
}

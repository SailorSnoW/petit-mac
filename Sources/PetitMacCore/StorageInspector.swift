import Foundation

public struct StorageSummary: Equatable, Sendable {
    public let gameBytes: Int64
    public let runtimeBytes: Int64
    public let cacheBytes: Int64
    public let volumeFreeBytes: Int64

    public init(
        gameBytes: Int64 = 0,
        runtimeBytes: Int64 = 0,
        cacheBytes: Int64 = 0,
        volumeFreeBytes: Int64 = 0
    ) {
        self.gameBytes = gameBytes
        self.runtimeBytes = runtimeBytes
        self.cacheBytes = cacheBytes
        self.volumeFreeBytes = volumeFreeBytes
    }

    public var totalManagedBytes: Int64 {
        gameBytes + runtimeBytes + cacheBytes
    }
}

public enum StorageInspector {
    public static func inspect(
        gameDirectory: URL,
        runtimeDirectory: URL,
        prefixDirectory: URL,
        cacheDirectories: [URL]
    ) -> StorageSummary {
        let gameBytes = directorySize(at: gameDirectory)
        let runtimeBytes = directorySize(at: runtimeDirectory) + directorySize(at: prefixDirectory)
        let cacheBytes = cacheDirectories.reduce(Int64(0)) { $0 + directorySize(at: $1) }
        let freeBytes = availableCapacity(for: gameDirectory)
        return StorageSummary(
            gameBytes: gameBytes,
            runtimeBytes: runtimeBytes,
            cacheBytes: cacheBytes,
            volumeFreeBytes: freeBytes
        )
    }

    public static func availableCapacity(for url: URL) -> Int64 {
        var probe = url
        let fileManager = FileManager.default
        while !fileManager.fileExists(atPath: probe.path) {
            let parent = probe.deletingLastPathComponent()
            if parent.path == probe.path { break }
            probe = parent
        }
        guard
            let values = try? probe.resourceValues(forKeys: [
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeAvailableCapacityKey,
            ])
        else {
            return 0
        }
        if let important = values.volumeAvailableCapacityForImportantUsage {
            return important
        }
        if let regular = values.volumeAvailableCapacity {
            return Int64(regular)
        }
        return 0
    }

    public static func directorySize(at url: URL) -> Int64 {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else { return 0 }
        // Do not skip package descendants so bundles like `wswine.bundle` are measured accurately.
        guard
            let enumerator = fileManager.enumerator(
                at: url,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
                options: []
            )
        else {
            return 0
        }

        var total: Int64 = 0
        while let fileURL = enumerator.nextObject() as? URL {
            guard
                let values = try? fileURL.resourceValues(forKeys: [
                    .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
                ]),
                values.isSymbolicLink != true,
                values.isRegularFile == true,
                let size = values.fileSize
            else {
                continue
            }
            total += Int64(size)
        }
        return total
    }
}

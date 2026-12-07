import Foundation

public struct SophonVerificationSummary: Equatable, Sendable {
    public let totalFiles: Int
    public let verifiedFiles: Int
    public let repairedFiles: Int

    public init(totalFiles: Int, verifiedFiles: Int, repairedFiles: Int) {
        self.totalFiles = totalFiles
        self.verifiedFiles = verifiedFiles
        self.repairedFiles = repairedFiles
    }
}

public actor SophonInstaller {
    private let client: SophonClient
    private let maxConcurrentChunks: Int

    public init(
        client: SophonClient = SophonClient(),
        maxConcurrentChunks: Int = 6
    ) {
        self.client = client
        self.maxConcurrentChunks = max(1, maxConcurrentChunks)
    }

    public func installOrRepair(
        build: SophonBuild,
        voices: [VoiceLanguage],
        to installDirectory: URL,
        onProgress: @escaping @Sendable (SophonProgress) -> Void,
        onLog: @escaping @Sendable (LogEntry.Level, String) -> Void
    ) async throws -> SophonVerificationSummary {
        try Task.checkCancellation()

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: installDirectory, withIntermediateDirectories: true)

        let descriptors = build.selectedManifests(voices: voices)
        guard !descriptors.isEmpty else {
            throw SophonError.missingManifest("game")
        }

        onProgress(
            SophonProgress(
                phase: .fetchingMetadata,
                completedBytes: 0,
                totalBytes: 0
            )
        )
        onLog(
            .info,
            "Fetching \(descriptors.count) Sophon manifest(s) for Petit Planet \(build.tag)…"
        )

        var workItems: [(descriptor: SophonManifestDescriptor, file: SophonFileEntry)] = []
        var seenPaths = Set<String>()

        for descriptor in descriptors {
            try Task.checkCancellation()
            let manifest = try await client.fetchManifest(descriptor: descriptor)
            for file in manifest.files {
                let key = file.relativePath.lowercased()
                if seenPaths.insert(key).inserted {
                    workItems.append((descriptor, file))
                }
            }
        }

        let totalFiles = workItems.count
        let totalUncompressedBytes = workItems.reduce(Int64(0)) { $0 + $1.file.size }
        onLog(
            .info,
            "Manifest decoded: \(totalFiles) files (\(ByteCountFormatter.string(fromByteCount: totalUncompressedBytes, countStyle: .file)))."
        )

        // Phase 1: Verify already-present files (enables instant resume, update, and repair).
        var missingOrCorrupt: [(descriptor: SophonManifestDescriptor, file: SophonFileEntry)] = []
        var verifiedFiles = 0
        var alreadyValidBytes: Int64 = 0

        for (index, item) in workItems.enumerated() {
            try Task.checkCancellation()
            let destination = installDirectory.appendingPathComponent(item.file.relativePath)

            if isFileValid(
                at: destination, expectedSize: item.file.size, expectedMD5: item.file.md5)
            {
                verifiedFiles += 1
                alreadyValidBytes += item.file.size
            } else {
                missingOrCorrupt.append(item)
            }

            if index % 40 == 0 || index == totalFiles - 1 {
                onProgress(
                    SophonProgress(
                        phase: .verifying,
                        completedBytes: alreadyValidBytes,
                        totalBytes: totalUncompressedBytes,
                        completedFiles: index + 1,
                        totalFiles: totalFiles,
                        currentFile: item.file.relativePath
                    )
                )
            }
        }

        if missingOrCorrupt.isEmpty {
            onLog(.info, "All \(totalFiles) files verified — installation is up to date.")
            onProgress(
                SophonProgress(
                    phase: .completed,
                    completedBytes: totalUncompressedBytes,
                    totalBytes: totalUncompressedBytes,
                    completedFiles: totalFiles,
                    totalFiles: totalFiles
                )
            )
            return SophonVerificationSummary(
                totalFiles: totalFiles,
                verifiedFiles: verifiedFiles,
                repairedFiles: 0
            )
        }

        let bytesToDownload = missingOrCorrupt.reduce(Int64(0)) { $0 + $1.file.size }
        onLog(
            .info,
            "Downloading \(missingOrCorrupt.count) file(s) (\(ByteCountFormatter.string(fromByteCount: bytesToDownload, countStyle: .file)))…"
        )

        // Phase 2: Download missing/updated files with chunk-level concurrency & verification.
        let startedAt = Date()
        var sessionDownloadedBytes: Int64 = 0
        var completedCount = verifiedFiles
        var lastReportAt = Date.distantPast

        for item in missingOrCorrupt {
            try Task.checkCancellation()
            let destination = installDirectory.appendingPathComponent(item.file.relativePath)
            let parent = destination.deletingLastPathComponent()
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)

            if item.file.size == 0 || item.file.chunks.isEmpty {
                try Data().write(to: destination, options: .atomic)
            } else {
                try await downloadAndAssembleFile(
                    descriptor: item.descriptor,
                    file: item.file,
                    to: destination
                ) { chunkBytes in
                    sessionDownloadedBytes += chunkBytes
                    let now = Date()
                    if now.timeIntervalSince(lastReportAt) >= 0.15 {
                        lastReportAt = now
                        let elapsed = max(now.timeIntervalSince(startedAt), 0.1)
                        let speed = Double(sessionDownloadedBytes) / elapsed
                        onProgress(
                            SophonProgress(
                                phase: .downloading,
                                completedBytes: alreadyValidBytes + sessionDownloadedBytes,
                                totalBytes: totalUncompressedBytes,
                                bytesPerSecond: speed,
                                completedFiles: completedCount,
                                totalFiles: totalFiles,
                                currentFile: item.file.relativePath
                            )
                        )
                    }
                }
            }

            completedCount += 1
            let now = Date()
            let elapsed = max(now.timeIntervalSince(startedAt), 0.1)
            let speed = Double(sessionDownloadedBytes) / elapsed
            if now.timeIntervalSince(lastReportAt) >= 0.12 || completedCount == totalFiles {
                lastReportAt = now
                onProgress(
                    SophonProgress(
                        phase: .downloading,
                        completedBytes: min(
                            alreadyValidBytes + sessionDownloadedBytes,
                            totalUncompressedBytes
                        ),
                        totalBytes: totalUncompressedBytes,
                        bytesPerSecond: speed,
                        completedFiles: completedCount,
                        totalFiles: totalFiles,
                        currentFile: item.file.relativePath
                    )
                )
            }
        }

        onLog(
            .info,
            "Petit Planet \(build.tag) ready (\(missingOrCorrupt.count) file(s) written and verified)."
        )
        onProgress(
            SophonProgress(
                phase: .completed,
                completedBytes: totalUncompressedBytes,
                totalBytes: totalUncompressedBytes,
                completedFiles: totalFiles,
                totalFiles: totalFiles
            )
        )

        return SophonVerificationSummary(
            totalFiles: totalFiles,
            verifiedFiles: verifiedFiles,
            repairedFiles: missingOrCorrupt.count
        )
    }

    private func downloadAndAssembleFile(
        descriptor: SophonManifestDescriptor,
        file: SophonFileEntry,
        to destination: URL,
        onChunkBytes: (Int64) -> Void
    ) async throws {
        let fileManager = FileManager.default
        let partURL = destination.deletingLastPathComponent().appendingPathComponent(
            ".\(destination.lastPathComponent).petitmac-part"
        )
        if fileManager.fileExists(atPath: partURL.path) {
            try? fileManager.removeItem(at: partURL)
        }
        fileManager.createFile(atPath: partURL.path, contents: nil)
        defer {
            if fileManager.fileExists(atPath: partURL.path) {
                try? fileManager.removeItem(at: partURL)
            }
        }

        let handle = try FileHandle(forWritingTo: partURL)
        do {
            try handle.truncate(atOffset: UInt64(max(file.size, 0)))
        } catch {
            try? handle.close()
            throw error
        }

        let chunks = file.chunks
        let client = self.client
        let concurrency = min(maxConcurrentChunks, max(chunks.count, 1))

        do {
            try await withThrowingTaskGroup(of: (Int64, Data).self) { group in
                var nextIndex = 0

                func enqueueNext() {
                    guard nextIndex < chunks.count else { return }
                    let chunk = chunks[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        let data = try await Self.fetchChunkWithRetry(
                            client: client,
                            descriptor: descriptor,
                            chunk: chunk
                        )
                        return (chunk.fileOffset, data)
                    }
                }

                for _ in 0..<concurrency {
                    enqueueNext()
                }

                while let (offset, decodedData) = try await group.next() {
                    try Task.checkCancellation()
                    try handle.seek(toOffset: UInt64(offset))
                    try handle.write(contentsOf: decodedData)
                    onChunkBytes(Int64(decodedData.count))
                    enqueueNext()
                }
            }
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }

        let actualMD5 = try SophonClient.md5Hex(ofFileAt: partURL)
        guard actualMD5 == file.md5.lowercased() else {
            throw SophonError.checksumMismatch(file: file.relativePath)
        }

        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: partURL, to: destination)
    }

    private static func fetchChunkWithRetry(
        client: SophonClient,
        descriptor: SophonManifestDescriptor,
        chunk: SophonChunkRef
    ) async throws -> Data {
        var lastError: Error?
        for attempt in 0..<3 {
            try Task.checkCancellation()
            do {
                return try await client.fetchChunkData(descriptor: descriptor, chunk: chunk)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                if attempt < 2 {
                    try await Task.sleep(for: .milliseconds(300 * (attempt + 1)))
                }
            }
        }
        throw lastError ?? SophonError.checksumMismatch(file: chunk.id)
    }

    private func isFileValid(at url: URL, expectedSize: Int64, expectedMD5: String) -> Bool {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else { return false }
        guard
            let attributes = try? fileManager.attributesOfItem(atPath: url.path),
            let fileSize = attributes[.size] as? NSNumber,
            fileSize.int64Value == expectedSize
        else {
            return false
        }
        guard let actualMD5 = try? SophonClient.md5Hex(ofFileAt: url) else {
            return false
        }
        return actualMD5 == expectedMD5.lowercased()
    }
}

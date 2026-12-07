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
    private struct FileWorkItem: Sendable {
        let descriptor: SophonManifestDescriptor
        let file: SophonFileEntry
    }

    private struct DownloadProgressTracker {
        let startedAt = Date()
        let alreadyValidBytes: Int64
        let totalUncompressedBytes: Int64
        let totalFiles: Int
        let onProgress: @Sendable (SophonProgress) -> Void

        var sessionDownloadedBytes: Int64 = 0
        var completedFiles: Int
        var lastReportAt = Date.distantPast

        init(
            alreadyValidBytes: Int64,
            totalUncompressedBytes: Int64,
            verifiedFiles: Int,
            totalFiles: Int,
            onProgress: @escaping @Sendable (SophonProgress) -> Void
        ) {
            self.alreadyValidBytes = alreadyValidBytes
            self.totalUncompressedBytes = totalUncompressedBytes
            self.completedFiles = verifiedFiles
            self.totalFiles = totalFiles
            self.onProgress = onProgress
        }

        mutating func recordChunk(bytes: Int64, currentFile: String) {
            sessionDownloadedBytes += bytes
            emit(currentFile: currentFile, force: false)
        }

        mutating func recordCompletedFile(bytes: Int64, currentFile: String) {
            sessionDownloadedBytes += bytes
            completedFiles += 1
            emit(currentFile: currentFile, force: completedFiles == totalFiles)
        }

        mutating func recordCompletedMultiChunkFile(currentFile: String) {
            completedFiles += 1
            emit(currentFile: currentFile, force: completedFiles == totalFiles)
        }

        private mutating func emit(currentFile: String, force: Bool) {
            let now = Date()
            guard force || now.timeIntervalSince(lastReportAt) >= 0.12 else { return }
            lastReportAt = now
            let elapsed = max(now.timeIntervalSince(startedAt), 0.1)
            let speed = Double(sessionDownloadedBytes) / elapsed
            onProgress(
                SophonProgress(
                    phase: .downloading,
                    completedBytes: min(
                        alreadyValidBytes + sessionDownloadedBytes,
                        totalUncompressedBytes
                    ),
                    totalBytes: totalUncompressedBytes,
                    bytesPerSecond: speed,
                    completedFiles: completedFiles,
                    totalFiles: totalFiles,
                    currentFile: currentFile
                )
            )
        }
    }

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

        var workItems: [FileWorkItem] = []
        var seenPaths = Set<String>()

        for descriptor in descriptors {
            try Task.checkCancellation()
            let manifest = try await client.fetchManifest(descriptor: descriptor)
            for file in manifest.files {
                let key = file.relativePath.lowercased()
                if seenPaths.insert(key).inserted {
                    workItems.append(FileWorkItem(descriptor: descriptor, file: file))
                }
            }
        }

        let totalFiles = workItems.count
        let totalUncompressedBytes = workItems.reduce(Int64(0)) { $0 + $1.file.size }
        onLog(
            .info,
            "Manifest decoded: \(totalFiles) files (\(ByteCountFormatter.string(fromByteCount: totalUncompressedBytes, countStyle: .file)))."
        )

        // Phase 1: Verify already-present files concurrently (enables fast resume, update, and repair).
        var missingOrCorrupt: [FileWorkItem] = []
        var verifiedFiles = 0
        var alreadyValidBytes: Int64 = 0

        if !workItems.isEmpty {
            var validity = Array(repeating: false, count: totalFiles)
            var checkedCount = 0
            var lastVerifyReportAt = Date.distantPast
            let verifyConcurrency = min(maxConcurrentChunks, totalFiles)

            try await withThrowingTaskGroup(of: (Int, Bool).self) { group in
                var nextIndex = 0

                func enqueueNext() {
                    guard nextIndex < totalFiles else { return }
                    let idx = nextIndex
                    nextIndex += 1
                    let item = workItems[idx]
                    let destination = installDirectory.appendingPathComponent(
                        item.file.relativePath
                    )
                    group.addTask {
                        let isValid = try Self.isFileValid(
                            at: destination,
                            expectedSize: item.file.size,
                            expectedMD5: item.file.md5
                        )
                        return (idx, isValid)
                    }
                }

                for _ in 0..<verifyConcurrency {
                    enqueueNext()
                }

                while let (idx, isValid) = try await group.next() {
                    try Task.checkCancellation()
                    validity[idx] = isValid
                    checkedCount += 1
                    if isValid {
                        verifiedFiles += 1
                        alreadyValidBytes += workItems[idx].file.size
                    }

                    let now = Date()
                    if checkedCount == totalFiles
                        || checkedCount == 1
                        || now.timeIntervalSince(lastVerifyReportAt) >= 0.1
                    {
                        lastVerifyReportAt = now
                        onProgress(
                            SophonProgress(
                                phase: .verifying,
                                completedBytes: alreadyValidBytes,
                                totalBytes: totalUncompressedBytes,
                                completedFiles: checkedCount,
                                totalFiles: totalFiles,
                                currentFile: workItems[idx].file.relativePath
                            )
                        )
                    }

                    enqueueNext()
                }
            }

            missingOrCorrupt.reserveCapacity(totalFiles - verifiedFiles)
            for (idx, item) in workItems.enumerated() where !validity[idx] {
                missingOrCorrupt.append(item)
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

        // Pre-create all required parent directories once before concurrent writes.
        var createdDirectories = Set<String>()
        for item in missingOrCorrupt {
            let parent =
                installDirectory
                .appendingPathComponent(item.file.relativePath)
                .deletingLastPathComponent()
            if createdDirectories.insert(parent.path).inserted {
                try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
            }
        }

        // Phase 2: Download missing/updated files.
        // Single-chunk/empty files are downloaded concurrently across files;
        // large multi-chunk files use chunk-level concurrency.
        var tracker = DownloadProgressTracker(
            alreadyValidBytes: alreadyValidBytes,
            totalUncompressedBytes: totalUncompressedBytes,
            verifiedFiles: verifiedFiles,
            totalFiles: totalFiles,
            onProgress: onProgress
        )

        let deferredExecutableItems = missingOrCorrupt.filter {
            Self.isMainExecutable($0.file.relativePath)
        }
        let standardItems = missingOrCorrupt.filter {
            !Self.isMainExecutable($0.file.relativePath)
        }
        let singleChunkItems = standardItems.filter {
            $0.file.size == 0 || $0.file.chunks.count <= 1
        }
        let multiChunkItems = standardItems.filter {
            $0.file.size > 0 && $0.file.chunks.count > 1
        }

        if !singleChunkItems.isEmpty {
            let client = self.client
            let concurrency = min(maxConcurrentChunks, singleChunkItems.count)

            try await withThrowingTaskGroup(of: (Int64, String).self) { group in
                var nextIndex = 0

                func enqueueNext() {
                    guard nextIndex < singleChunkItems.count else { return }
                    let item = singleChunkItems[nextIndex]
                    nextIndex += 1
                    let destination = installDirectory.appendingPathComponent(
                        item.file.relativePath
                    )
                    group.addTask {
                        let written = try await Self.downloadSingleChunkOrEmptyFile(
                            client: client,
                            descriptor: item.descriptor,
                            file: item.file,
                            to: destination
                        )
                        return (written, item.file.relativePath)
                    }
                }

                for _ in 0..<concurrency {
                    enqueueNext()
                }

                while let (writtenBytes, relativePath) = try await group.next() {
                    try Task.checkCancellation()
                    tracker.recordCompletedFile(bytes: writtenBytes, currentFile: relativePath)
                    enqueueNext()
                }
            }
        }

        for item in multiChunkItems {
            try Task.checkCancellation()
            let destination = installDirectory.appendingPathComponent(item.file.relativePath)
            try await downloadAndAssembleMultiChunkFile(
                descriptor: item.descriptor,
                file: item.file,
                to: destination,
                tracker: &tracker
            )
            tracker.recordCompletedMultiChunkFile(currentFile: item.file.relativePath)
        }

        // Write PetitPlanet.exe last so an incomplete download never looks launchable on disk.
        for item in deferredExecutableItems {
            try Task.checkCancellation()
            let destination = installDirectory.appendingPathComponent(item.file.relativePath)
            if item.file.size == 0 || item.file.chunks.count <= 1 {
                let written = try await Self.downloadSingleChunkOrEmptyFile(
                    client: client,
                    descriptor: item.descriptor,
                    file: item.file,
                    to: destination
                )
                tracker.recordCompletedFile(bytes: written, currentFile: item.file.relativePath)
            } else {
                try await downloadAndAssembleMultiChunkFile(
                    descriptor: item.descriptor,
                    file: item.file,
                    to: destination,
                    tracker: &tracker
                )
                tracker.recordCompletedMultiChunkFile(currentFile: item.file.relativePath)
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

    private static func downloadSingleChunkOrEmptyFile(
        client: SophonClient,
        descriptor: SophonManifestDescriptor,
        file: SophonFileEntry,
        to destination: URL
    ) async throws -> Int64 {
        try Task.checkCancellation()

        if file.size == 0 {
            if !file.md5.isEmpty {
                let emptyMD5 = SophonClient.md5Hex(of: Data())
                guard emptyMD5 == file.md5.lowercased() else {
                    throw SophonError.checksumMismatch(file: file.relativePath)
                }
            }
            try Data().write(to: destination, options: .atomic)
            return 0
        }

        guard let chunk = file.chunks.first else {
            throw SophonError.checksumMismatch(file: file.relativePath)
        }
        let decodedData = try await fetchChunkWithRetry(
            client: client,
            descriptor: descriptor,
            chunk: chunk
        )

        let fileManager = FileManager.default
        let partURL = destination.deletingLastPathComponent().appendingPathComponent(
            ".\(destination.lastPathComponent).petitmac-part"
        )
        if fileManager.fileExists(atPath: partURL.path) {
            try? fileManager.removeItem(at: partURL)
        }
        defer {
            if fileManager.fileExists(atPath: partURL.path) {
                try? fileManager.removeItem(at: partURL)
            }
        }

        let fastPathVerified =
            chunk.fileOffset == 0
            && Int64(decodedData.count) == file.size
            && chunk.decodedMD5.lowercased() == file.md5.lowercased()

        if fastPathVerified {
            try decodedData.write(to: partURL)
        } else {
            fileManager.createFile(atPath: partURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: partURL)
            do {
                try handle.truncate(atOffset: UInt64(file.size))
                try handle.seek(toOffset: UInt64(chunk.fileOffset))
                try handle.write(contentsOf: decodedData)
                try handle.close()
            } catch {
                try? handle.close()
                throw error
            }

            let actualMD5 = try SophonClient.md5Hex(ofFileAt: partURL)
            guard actualMD5 == file.md5.lowercased() else {
                throw SophonError.checksumMismatch(file: file.relativePath)
            }
        }

        try replaceFileAtomically(at: destination, with: partURL)
        return Int64(decodedData.count)
    }

    private func downloadAndAssembleMultiChunkFile(
        descriptor: SophonManifestDescriptor,
        file: SophonFileEntry,
        to destination: URL,
        tracker: inout DownloadProgressTracker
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
                    tracker.recordChunk(
                        bytes: Int64(decodedData.count),
                        currentFile: file.relativePath
                    )
                    enqueueNext()
                }
            }
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }

        let actualMD5 = try SophonClient.md5Hex(ofFileAt: partURL)
        guard actualMD5 == file.md5.lowercased() else {
            throw SophonError.checksumMismatch(file: file.relativePath)
        }

        try Self.replaceFileAtomically(at: destination, with: partURL)
    }

    private static func replaceFileAtomically(at destination: URL, with source: URL) throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: destination.path) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: source)
        } else {
            try fileManager.moveItem(at: source, to: destination)
        }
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
            } catch let error as URLError where error.code == .cancelled {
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

    private static func isMainExecutable(_ relativePath: String) -> Bool {
        relativePath.lowercased() == "petitplanet.exe"
    }

    private static func isFileValid(at url: URL, expectedSize: Int64, expectedMD5: String) throws
        -> Bool
    {
        try Task.checkCancellation()
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else { return false }
        guard
            let attributes = try? fileManager.attributesOfItem(atPath: url.path),
            let fileSize = attributes[.size] as? NSNumber,
            fileSize.int64Value == expectedSize
        else {
            return false
        }
        do {
            let actualMD5 = try SophonClient.md5HexCancellable(ofFileAt: url)
            return actualMD5 == expectedMD5.lowercased()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return false
        }
    }
}

import Foundation
import Testing

@testable import PetitMacCore

private struct StubSophonHTTP: HTTPDataFetching {
    let responses: [String: (Data, Int)]

    func data(from url: URL) async throws -> (Data, Int) {
        if let exact = responses[url.absoluteString] {
            return exact
        }
        return (Data(), 404)
    }
}

private enum TestProtobufBuilder {
    static func varint(_ value: UInt64) -> Data {
        var data = Data()
        var current = value
        while true {
            var byte = UInt8(current & 0x7F)
            current >>= 7
            if current != 0 {
                byte |= 0x80
            }
            data.append(byte)
            if current == 0 { break }
        }
        return data
    }

    static func tag(field: Int, wireType: Int) -> Data {
        varint(UInt64((field << 3) | wireType))
    }

    static func stringField(_ field: Int, _ value: String) -> Data {
        bytesField(field, Data(value.utf8))
    }

    static func bytesField(_ field: Int, _ value: Data) -> Data {
        var out = tag(field: field, wireType: 2)
        out.append(varint(UInt64(value.count)))
        out.append(value)
        return out
    }

    static func uint64Field(_ field: Int, _ value: UInt64) -> Data {
        var out = tag(field: field, wireType: 0)
        out.append(varint(value))
        return out
    }

    static func makeChunk(
        id: String,
        decodedMD5: String,
        offset: Int64,
        compressedSize: Int64,
        decodedSize: Int64
    ) -> Data {
        var out = Data()
        out.append(stringField(1, id))
        out.append(stringField(2, decodedMD5))
        out.append(uint64Field(3, UInt64(offset)))
        out.append(uint64Field(4, UInt64(compressedSize)))
        out.append(uint64Field(5, UInt64(decodedSize)))
        return out
    }

    static func makeFileEntry(
        path: String,
        type: UInt64 = 0,
        size: Int64,
        md5: String,
        chunks: [Data]
    ) -> Data {
        var out = Data()
        out.append(stringField(1, path))
        for chunk in chunks {
            out.append(bytesField(2, chunk))
        }
        if type != 0 {
            out.append(uint64Field(3, type))
        }
        out.append(uint64Field(4, UInt64(size)))
        out.append(stringField(5, md5))
        return out
    }
}

@Suite("Sophon Delivery & Zstd")
struct SophonTests {
    @Test("Decompresses valid Zstandard frame and rejects corrupt input")
    func zstdDecompression() throws {
        // Valid zstd frame for UTF-8 string "Petit Planet":
        // Magic 28 B5 2F FD, Frame_Header_Descriptor 20 (single segment, 1-byte FCS),
        // FCS 0C (12 bytes), Raw block header 0x61 0x00 0x00 (last=1, type=0 raw, size=12),
        // followed by "Petit Planet".
        let payload = Data("Petit Planet".utf8)
        var frame = Data([0x28, 0xB5, 0x2F, 0xFD, 0x20, 0x0C, 0x61, 0x00, 0x00])
        frame.append(payload)

        let decoded = try ZstdDecoder.decompress(frame)
        #expect(decoded == payload)

        #expect(throws: ZstdError.outputLimitExceeded(4)) {
            _ = try ZstdDecoder.decompress(frame, maxOutputBytes: 4)
        }

        #expect(throws: ZstdError.self) {
            _ = try ZstdDecoder.decompress(Data([0xDE, 0xAD, 0xBE, 0xEF]))
        }

        let truncated = frame.prefix(frame.count - 3)
        #expect(throws: ZstdError.truncatedFrame) {
            _ = try ZstdDecoder.decompress(Data(truncated))
        }
    }

    @Test("Decompresses highly-compressible RLE Zstandard frame exceeding output chunk buffer")
    func zstdDecompressionExceedingSingleOutputBuffer() throws {
        // Construct a valid zstd frame with two RLE blocks of 128 KB each (256 KB total),
        // which exceeds the streaming drain buffer while consuming only 15 input bytes.
        // Header: Magic (4) + FHD 0xA0 (Single_Segment=1, FCS_Field_Size=2 -> 4-byte FCS)
        // FCS: 262_144 (0x00040000 little-endian)
        // Block 1: last=0, type=1 (RLE), size=131_072 -> header = (131072 << 3) | (1 << 1) | 0 = 0x100002
        //   3-byte LE: 0x02, 0x00, 0x10, followed by byte 0x41 ('A')
        // Block 2: last=1, type=1 (RLE), size=131_072 -> header = (131072 << 3) | (1 << 1) | 1 = 0x100003
        //   3-byte LE: 0x03, 0x00, 0x10, followed by byte 0x42 ('B')
        let frame = Data([
            0x28, 0xB5, 0x2F, 0xFD,
            0xA0,
            0x00, 0x00, 0x04, 0x00,
            0x02, 0x00, 0x10, 0x41,
            0x03, 0x00, 0x10, 0x42,
        ])

        let decoded = try ZstdDecoder.decompress(frame)
        #expect(decoded.count == 262_144)
        #expect(decoded.prefix(131_072).allSatisfy { $0 == 0x41 })
        #expect(decoded.suffix(131_072).allSatisfy { $0 == 0x42 })
    }

    @Test("Decodes Sophon manifest protobuf and blocks unsafe path traversal")
    func manifestDecodeAndPathSafety() throws {
        let chunk = TestProtobufBuilder.makeChunk(
            id: "chunk_a",
            decodedMD5: "d41d8cd98f00b204e9800998ecf8427e",
            offset: 0,
            compressedSize: 4,
            decodedSize: 4
        )
        let dirEntry = TestProtobufBuilder.makeFileEntry(
            path: "PetitPlanet_Data",
            type: 64,
            size: 0,
            md5: "",
            chunks: []
        )
        let fileEntry = TestProtobufBuilder.makeFileEntry(
            path: "PetitPlanet_Data\\data.bin",
            size: 4,
            md5: "098f6bcd4621d373cade4e832627b4f6",
            chunks: [chunk]
        )
        var manifestBytes = Data()
        manifestBytes.append(TestProtobufBuilder.bytesField(1, dirEntry))
        manifestBytes.append(TestProtobufBuilder.bytesField(1, fileEntry))

        let manifest = try SophonManifest.decode(protobuf: manifestBytes)
        #expect(manifest.files.count == 1)
        #expect(manifest.files[0].relativePath == "PetitPlanet_Data/data.bin")
        #expect(manifest.files[0].chunks.count == 1)

        let unsafeEntry = TestProtobufBuilder.makeFileEntry(
            path: "../escape.exe",
            size: 4,
            md5: "098f6bcd4621d373cade4e832627b4f6",
            chunks: [chunk]
        )
        let unsafeManifest = TestProtobufBuilder.bytesField(1, unsafeEntry)
        #expect(throws: SophonError.unsafeRelativePath("../escape.exe")) {
            _ = try SophonManifest.decode(protobuf: unsafeManifest)
        }
    }

    @Test("Validates Sophon CDN host policy and parses getBuild response")
    func buildParsingAndHostPolicy() throws {
        #expect(
            SophonClient.isAllowedCDNURL(
                URL(string: "https://autopatchos.hygxbgd.com/download/chunks/1")!
            )
        )
        #expect(
            !SophonClient.isAllowedCDNURL(
                URL(string: "https://untrusted.example.com/chunks/1")!
            )
        )

        let buildJSON = """
            {
              "retcode": 0,
              "message": "OK",
              "data": {
                "build_id": "build123",
                "tag": "1.0.0",
                "manifests": [
                  {
                    "category_id": "10260",
                    "matching_field": "game",
                    "manifest": {
                      "id": "m_game",
                      "checksum": "abc",
                      "compressed_size": "100",
                      "uncompressed_size": "200"
                    },
                    "manifest_download": {
                      "compression": 1,
                      "url_prefix": "https://autopatchos.hygxbgd.com/manifests"
                    },
                    "chunk_download": {
                      "compression": 1,
                      "url_prefix": "https://autopatchos.hygxbgd.com/chunks"
                    },
                    "stats": {
                      "compressed_size": "1000",
                      "uncompressed_size": "2000",
                      "file_count": "2",
                      "chunk_count": "4"
                    }
                  },
                  {
                    "category_id": "10493",
                    "matching_field": "en-us",
                    "manifest": {
                      "id": "m_en",
                      "checksum": "def",
                      "compressed_size": "50",
                      "uncompressed_size": "100"
                    },
                    "manifest_download": {
                      "compression": 1,
                      "url_prefix": "https://autopatchos.hygxbgd.com/manifests"
                    },
                    "chunk_download": {
                      "compression": 1,
                      "url_prefix": "https://autopatchos.hygxbgd.com/chunks"
                    },
                    "stats": {
                      "compressed_size": "500",
                      "uncompressed_size": "700",
                      "file_count": "1",
                      "chunk_count": "1"
                    }
                  }
                ]
              }
            }
            """

        let build = try SophonClient.parseBuildResponse(Data(buildJSON.utf8))
        #expect(build.tag == "1.0.0")
        let estimate = build.downloadEstimate(voices: [.english])
        #expect(estimate.downloadBytes == 1500)
        #expect(estimate.diskBytes == 2700)
    }

    @Test("Verifies compressed Sophon manifest MD5 against decompressed protobuf payload")
    func compressedManifestVerifiesDecompressedMD5() async throws {
        let chunk = TestProtobufBuilder.makeChunk(
            id: "c1",
            decodedMD5: SophonClient.md5Hex(of: Data("ok".utf8)),
            offset: 0,
            compressedSize: 2,
            decodedSize: 2
        )
        let fileEntry = TestProtobufBuilder.makeFileEntry(
            path: "PetitPlanet.exe",
            size: 2,
            md5: SophonClient.md5Hex(of: Data("ok".utf8)),
            chunks: [chunk]
        )
        let uncompressedManifest = TestProtobufBuilder.bytesField(1, fileEntry)
        let uncompressedMD5 = SophonClient.md5Hex(of: uncompressedManifest)

        // Wrap uncompressedManifest in a valid Zstandard frame (single raw block).
        let blockHeader = UInt32((uncompressedManifest.count << 3) | 1)
        var zstdManifest = Data([
            0x28, 0xB5, 0x2F, 0xFD,
            0x20,
            UInt8(uncompressedManifest.count),
            UInt8(blockHeader & 0xFF),
            UInt8((blockHeader >> 8) & 0xFF),
            UInt8((blockHeader >> 16) & 0xFF),
        ])
        zstdManifest.append(uncompressedManifest)
        #expect(SophonClient.md5Hex(of: zstdManifest) != uncompressedMD5)

        let descriptor = SophonManifestDescriptor(
            categoryID: "10260",
            matchingField: "game",
            manifestID: "m_zstd",
            manifestMD5: uncompressedMD5,
            manifestCompressedSize: Int64(zstdManifest.count),
            manifestUncompressedSize: Int64(uncompressedManifest.count),
            manifestURLPrefix: "https://autopatchos.hygxbgd.com/manifests",
            chunkURLPrefix: "https://autopatchos.hygxbgd.com/chunks",
            isManifestCompressed: true,
            isChunkCompressed: false,
            compressedTotalBytes: 2,
            uncompressedTotalBytes: 2,
            fileCount: 1,
            chunkCount: 1
        )

        let http = StubSophonHTTP(responses: [
            "https://autopatchos.hygxbgd.com/manifests/m_zstd": (zstdManifest, 200)
        ])
        let client = SophonClient(fetcher: http)
        let decoded = try await client.fetchManifest(descriptor: descriptor)
        #expect(decoded.files.count == 1)
        #expect(decoded.files[0].relativePath == "PetitPlanet.exe")
    }

    @Test("Installs, skips intact files on resume, and repairs corrupted files")
    func installerEndToEnd() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-sophon-install-\(UUID().uuidString)",
            isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let part1 = Data("Hello ".utf8)
        let part2 = Data("Petit Planet!".utf8)
        var fullFile = Data()
        fullFile.append(part1)
        fullFile.append(part2)
        let configPayload = Data("quality=high\n".utf8)

        let chunk1 = TestProtobufBuilder.makeChunk(
            id: "c1",
            decodedMD5: SophonClient.md5Hex(of: part1),
            offset: 0,
            compressedSize: Int64(part1.count),
            decodedSize: Int64(part1.count)
        )
        let chunk2 = TestProtobufBuilder.makeChunk(
            id: "c2",
            decodedMD5: SophonClient.md5Hex(of: part2),
            offset: Int64(part1.count),
            compressedSize: Int64(part2.count),
            decodedSize: Int64(part2.count)
        )
        let configChunk = TestProtobufBuilder.makeChunk(
            id: "c_cfg",
            decodedMD5: SophonClient.md5Hex(of: configPayload),
            offset: 0,
            compressedSize: Int64(configPayload.count),
            decodedSize: Int64(configPayload.count)
        )
        let multiChunkFile = TestProtobufBuilder.makeFileEntry(
            path: "PetitPlanet.exe",
            size: Int64(fullFile.count),
            md5: SophonClient.md5Hex(of: fullFile),
            chunks: [chunk1, chunk2]
        )
        let singleChunkFile = TestProtobufBuilder.makeFileEntry(
            path: "PetitPlanet_Data/config.ini",
            size: Int64(configPayload.count),
            md5: SophonClient.md5Hex(of: configPayload),
            chunks: [configChunk]
        )
        let emptyFile = TestProtobufBuilder.makeFileEntry(
            path: "PetitPlanet_Data/empty.flag",
            size: 0,
            md5: SophonClient.md5Hex(of: Data()),
            chunks: []
        )

        var manifestBytes = Data()
        manifestBytes.append(TestProtobufBuilder.bytesField(1, multiChunkFile))
        manifestBytes.append(TestProtobufBuilder.bytesField(1, singleChunkFile))
        manifestBytes.append(TestProtobufBuilder.bytesField(1, emptyFile))
        let manifestMD5 = SophonClient.md5Hex(of: manifestBytes)

        let totalBytes = Int64(fullFile.count + configPayload.count)
        let descriptor = SophonManifestDescriptor(
            categoryID: "10260",
            matchingField: "game",
            manifestID: "m1",
            manifestMD5: manifestMD5,
            manifestCompressedSize: Int64(manifestBytes.count),
            manifestUncompressedSize: Int64(manifestBytes.count),
            manifestURLPrefix: "https://autopatchos.hygxbgd.com/manifests",
            chunkURLPrefix: "https://autopatchos.hygxbgd.com/chunks",
            isManifestCompressed: false,
            isChunkCompressed: false,
            compressedTotalBytes: totalBytes,
            uncompressedTotalBytes: totalBytes,
            fileCount: 3,
            chunkCount: 3
        )
        let build = SophonBuild(buildID: "b1", tag: "1.0.0", manifests: [descriptor])

        let http = StubSophonHTTP(responses: [
            "https://autopatchos.hygxbgd.com/manifests/m1": (manifestBytes, 200),
            "https://autopatchos.hygxbgd.com/chunks/c1": (part1, 200),
            "https://autopatchos.hygxbgd.com/chunks/c2": (part2, 200),
            "https://autopatchos.hygxbgd.com/chunks/c_cfg": (configPayload, 200),
        ])

        let installer = SophonInstaller(client: SophonClient(fetcher: http), maxConcurrentChunks: 2)

        // 1. Fresh install (multi-chunk, single-chunk, and empty file)
        let first = try await installer.installOrRepair(
            build: build,
            voices: [],
            to: tempDir,
            onProgress: { _ in },
            onLog: { _, _ in }
        )
        #expect(
            first == SophonVerificationSummary(totalFiles: 3, verifiedFiles: 0, repairedFiles: 3))
        let installedData = try Data(contentsOf: tempDir.appendingPathComponent("PetitPlanet.exe"))
        #expect(installedData == fullFile)
        let installedConfig = try Data(
            contentsOf: tempDir.appendingPathComponent("PetitPlanet_Data/config.ini"))
        #expect(installedConfig == configPayload)
        #expect(
            FileManager.default.fileExists(
                atPath: tempDir.appendingPathComponent("PetitPlanet_Data/empty.flag").path
            )
        )

        // 2. Re-run verifies intact files and downloads nothing
        let second = try await installer.installOrRepair(
            build: build,
            voices: [],
            to: tempDir,
            onProgress: { _ in },
            onLog: { _, _ in }
        )
        #expect(
            second == SophonVerificationSummary(totalFiles: 3, verifiedFiles: 3, repairedFiles: 0))

        // 3. Corrupt one file and verify repair restores only that file
        try Data("corrupted".utf8).write(to: tempDir.appendingPathComponent("PetitPlanet.exe"))
        let third = try await installer.installOrRepair(
            build: build,
            voices: [],
            to: tempDir,
            onProgress: { _ in },
            onLog: { _, _ in }
        )
        #expect(
            third == SophonVerificationSummary(totalFiles: 3, verifiedFiles: 2, repairedFiles: 1))
        let repairedData = try Data(contentsOf: tempDir.appendingPathComponent("PetitPlanet.exe"))
        #expect(repairedData == fullFile)
    }

    @Test("Never promotes interrupted installs to installed even when PetitPlanet.exe exists")
    func interruptedInstallReconcilesToPaused() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-reconcile-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try Data([0x4D, 0x5A]).write(to: tempDir.appendingPathComponent("PetitPlanet.exe"))

        let interrupted = GameInstallRecord(
            installDirectoryPath: tempDir.path,
            status: .installing
        )
        #expect(interrupted.hasExecutableOnDisk)
        #expect(interrupted.reconciledWithDisk().status == .paused)

        let complete = GameInstallRecord(
            installDirectoryPath: tempDir.path,
            installedVersion: "1.0.0",
            status: .installed
        )
        #expect(complete.reconciledWithDisk().status == .installed)

        try FileManager.default.removeItem(at: tempDir.appendingPathComponent("PetitPlanet.exe"))
        #expect(complete.reconciledWithDisk().status == .notInstalled)
    }

    @Test("Writes PetitPlanet.exe last after all other single-chunk and multi-chunk files")
    func installerDefersMainExecutableUntilEnd() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-sophon-order-\(UUID().uuidString)",
            isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let exePayload = Data("MZ_EXE".utf8)
        let part1 = Data("ASSET_A_".utf8)
        let part2 = Data("ASSET_B".utf8)
        var assetFull = Data()
        assetFull.append(part1)
        assetFull.append(part2)

        let exeChunk = TestProtobufBuilder.makeChunk(
            id: "c_exe",
            decodedMD5: SophonClient.md5Hex(of: exePayload),
            offset: 0,
            compressedSize: Int64(exePayload.count),
            decodedSize: Int64(exePayload.count)
        )
        let assetChunk1 = TestProtobufBuilder.makeChunk(
            id: "c_a1",
            decodedMD5: SophonClient.md5Hex(of: part1),
            offset: 0,
            compressedSize: Int64(part1.count),
            decodedSize: Int64(part1.count)
        )
        let assetChunk2 = TestProtobufBuilder.makeChunk(
            id: "c_a2",
            decodedMD5: SophonClient.md5Hex(of: part2),
            offset: Int64(part1.count),
            compressedSize: Int64(part2.count),
            decodedSize: Int64(part2.count)
        )

        // Put single-chunk PetitPlanet.exe FIRST in the manifest to verify it is still written LAST.
        var manifestBytes = Data()
        manifestBytes.append(
            TestProtobufBuilder.bytesField(
                1,
                TestProtobufBuilder.makeFileEntry(
                    path: "PetitPlanet.exe",
                    size: Int64(exePayload.count),
                    md5: SophonClient.md5Hex(of: exePayload),
                    chunks: [exeChunk]
                )
            )
        )
        manifestBytes.append(
            TestProtobufBuilder.bytesField(
                1,
                TestProtobufBuilder.makeFileEntry(
                    path: "PetitPlanet_Data/big.pak",
                    size: Int64(assetFull.count),
                    md5: SophonClient.md5Hex(of: assetFull),
                    chunks: [assetChunk1, assetChunk2]
                )
            )
        )

        let totalBytes = Int64(exePayload.count + assetFull.count)
        let descriptor = SophonManifestDescriptor(
            categoryID: "10260",
            matchingField: "game",
            manifestID: "m_order",
            manifestMD5: SophonClient.md5Hex(of: manifestBytes),
            manifestCompressedSize: Int64(manifestBytes.count),
            manifestUncompressedSize: Int64(manifestBytes.count),
            manifestURLPrefix: "https://autopatchos.hygxbgd.com/manifests",
            chunkURLPrefix: "https://autopatchos.hygxbgd.com/chunks",
            isManifestCompressed: false,
            isChunkCompressed: false,
            compressedTotalBytes: totalBytes,
            uncompressedTotalBytes: totalBytes,
            fileCount: 2,
            chunkCount: 3
        )
        let build = SophonBuild(buildID: "b_order", tag: "1.0.0", manifests: [descriptor])

        // Fail the second asset chunk to simulate an interrupted download.
        let failingHTTP = StubSophonHTTP(responses: [
            "https://autopatchos.hygxbgd.com/manifests/m_order": (manifestBytes, 200),
            "https://autopatchos.hygxbgd.com/chunks/c_exe": (exePayload, 200),
            "https://autopatchos.hygxbgd.com/chunks/c_a1": (part1, 200),
        ])
        let failingInstaller = SophonInstaller(
            client: SophonClient(fetcher: failingHTTP),
            maxConcurrentChunks: 2
        )

        await #expect(throws: Error.self) {
            _ = try await failingInstaller.installOrRepair(
                build: build,
                voices: [],
                to: tempDir,
                onProgress: { _ in },
                onLog: { _, _ in }
            )
        }
        #expect(
            !FileManager.default.fileExists(
                atPath: tempDir.appendingPathComponent("PetitPlanet.exe").path
            )
        )
    }

    @Test("Clamps Sophon decompression output limits and rejects unsafe asset identifiers")
    func outputLimitClampingAndIdentifierValidation() throws {
        let clamped = SophonClient.boundedOutputLimit(
            declared: Int64.max,
            slack: 1_048_576,
            minimum: 16 * 1024 * 1024,
            maximum: 256 * 1024 * 1024
        )
        #expect(clamped == 256 * 1024 * 1024)

        let negativeClamped = SophonClient.boundedOutputLimit(
            declared: -50,
            slack: 65_536,
            minimum: 16 * 1024 * 1024,
            maximum: 256 * 1024 * 1024
        )
        #expect(negativeClamped == 16 * 1024 * 1024)

        let descriptor = SophonManifestDescriptor(
            categoryID: "1",
            matchingField: "game",
            manifestID: "../evil",
            manifestMD5: "",
            manifestCompressedSize: 0,
            manifestUncompressedSize: 0,
            manifestURLPrefix: "https://autopatchos.hygxbgd.com/manifests",
            chunkURLPrefix: "https://autopatchos.hygxbgd.com/chunks",
            isManifestCompressed: false,
            isChunkCompressed: false,
            compressedTotalBytes: 0,
            uncompressedTotalBytes: 0,
            fileCount: 0,
            chunkCount: 0
        )
        #expect(descriptor.manifestDownloadURL == nil)
        #expect(descriptor.chunkDownloadURL(for: "chunk?foo=bar") == nil)
        #expect(descriptor.chunkDownloadURL(for: "a/b") == nil)
        #expect(descriptor.chunkDownloadURL(for: "valid_chunk_1") != nil)

        // Reject 10-byte varint with overflow bits in the 10th byte (> 0x01).
        var invalidVarint = Data([0x08])  // field 1, wire type 0 (varint)
        invalidVarint.append(contentsOf: Array(repeating: UInt8(0x80), count: 9))
        invalidVarint.append(0x02)
        var reader = ProtobufWireReader(invalidVarint)
        #expect(throws: ProtobufError.invalidVarint) {
            _ = try reader.nextField()
        }
    }

    @Test("Rejects non-empty manifest file with zero chunks and translates URLError.cancelled")
    func rejectsMissingChunksAndTranslatesURLErrorCancelled() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-sophon-edge-\(UUID().uuidString)",
            isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let badEntry = TestProtobufBuilder.makeFileEntry(
            path: "PetitPlanet_Data/broken.bin",
            size: 16,
            md5: SophonClient.md5Hex(of: Data("0123456789abcdef".utf8)),
            chunks: []
        )
        let manifestBytes = TestProtobufBuilder.bytesField(1, badEntry)
        let descriptor = SophonManifestDescriptor(
            categoryID: "1",
            matchingField: "game",
            manifestID: "m_bad",
            manifestMD5: SophonClient.md5Hex(of: manifestBytes),
            manifestCompressedSize: Int64(manifestBytes.count),
            manifestUncompressedSize: Int64(manifestBytes.count),
            manifestURLPrefix: "https://autopatchos.hygxbgd.com/manifests",
            chunkURLPrefix: "https://autopatchos.hygxbgd.com/chunks",
            isManifestCompressed: false,
            isChunkCompressed: false,
            compressedTotalBytes: 16,
            uncompressedTotalBytes: 16,
            fileCount: 1,
            chunkCount: 0
        )
        let build = SophonBuild(buildID: "b_bad", tag: "1.0.0", manifests: [descriptor])
        let http = StubSophonHTTP(responses: [
            "https://autopatchos.hygxbgd.com/manifests/m_bad": (manifestBytes, 200)
        ])
        let installer = SophonInstaller(client: SophonClient(fetcher: http), maxConcurrentChunks: 2)

        await #expect(throws: SophonError.checksumMismatch(file: "PetitPlanet_Data/broken.bin")) {
            _ = try await installer.installOrRepair(
                build: build,
                voices: [],
                to: tempDir,
                onProgress: { _ in },
                onLog: { _, _ in }
            )
        }

        struct CancellingChunkHTTP: HTTPDataFetching {
            let manifestBytes: Data
            func data(from url: URL) async throws -> (Data, Int) {
                if url.absoluteString.contains("/manifests/") {
                    return (manifestBytes, 200)
                }
                throw URLError(.cancelled)
            }
        }

        let payload = Data("chunk-body".utf8)
        let chunk = TestProtobufBuilder.makeChunk(
            id: "c_cancel",
            decodedMD5: SophonClient.md5Hex(of: payload),
            offset: 0,
            compressedSize: Int64(payload.count),
            decodedSize: Int64(payload.count)
        )
        let cancelEntry = TestProtobufBuilder.makeFileEntry(
            path: "PetitPlanet.exe",
            size: Int64(payload.count),
            md5: SophonClient.md5Hex(of: payload),
            chunks: [chunk]
        )
        let cancelManifest = TestProtobufBuilder.bytesField(1, cancelEntry)
        let cancelDescriptor = SophonManifestDescriptor(
            categoryID: "1",
            matchingField: "game",
            manifestID: "m_cancel",
            manifestMD5: SophonClient.md5Hex(of: cancelManifest),
            manifestCompressedSize: Int64(cancelManifest.count),
            manifestUncompressedSize: Int64(cancelManifest.count),
            manifestURLPrefix: "https://autopatchos.hygxbgd.com/manifests",
            chunkURLPrefix: "https://autopatchos.hygxbgd.com/chunks",
            isManifestCompressed: false,
            isChunkCompressed: false,
            compressedTotalBytes: Int64(payload.count),
            uncompressedTotalBytes: Int64(payload.count),
            fileCount: 1,
            chunkCount: 1
        )
        let cancelInstaller = SophonInstaller(
            client: SophonClient(fetcher: CancellingChunkHTTP(manifestBytes: cancelManifest)),
            maxConcurrentChunks: 2
        )

        await #expect(throws: CancellationError.self) {
            _ = try await cancelInstaller.installOrRepair(
                build: SophonBuild(
                    buildID: "b_cancel", tag: "1.0.0", manifests: [cancelDescriptor]),
                voices: [],
                to: tempDir,
                onProgress: { _ in },
                onLog: { _, _ in }
            )
        }
    }
}

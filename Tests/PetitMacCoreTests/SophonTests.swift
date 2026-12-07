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
        let fileEntry = TestProtobufBuilder.makeFileEntry(
            path: "PetitPlanet.exe",
            size: Int64(fullFile.count),
            md5: SophonClient.md5Hex(of: fullFile),
            chunks: [chunk1, chunk2]
        )
        let manifestBytes = TestProtobufBuilder.bytesField(1, fileEntry)
        let manifestMD5 = SophonClient.md5Hex(of: manifestBytes)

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
            compressedTotalBytes: Int64(fullFile.count),
            uncompressedTotalBytes: Int64(fullFile.count),
            fileCount: 1,
            chunkCount: 2
        )
        let build = SophonBuild(buildID: "b1", tag: "1.0.0", manifests: [descriptor])

        let http = StubSophonHTTP(responses: [
            "https://autopatchos.hygxbgd.com/manifests/m1": (manifestBytes, 200),
            "https://autopatchos.hygxbgd.com/chunks/c1": (part1, 200),
            "https://autopatchos.hygxbgd.com/chunks/c2": (part2, 200),
        ])

        let installer = SophonInstaller(client: SophonClient(fetcher: http), maxConcurrentChunks: 2)

        // 1. Fresh install
        let first = try await installer.installOrRepair(
            build: build,
            voices: [],
            to: tempDir,
            onProgress: { _ in },
            onLog: { _, _ in }
        )
        #expect(
            first == SophonVerificationSummary(totalFiles: 1, verifiedFiles: 0, repairedFiles: 1))
        let installedData = try Data(contentsOf: tempDir.appendingPathComponent("PetitPlanet.exe"))
        #expect(installedData == fullFile)

        // 2. Re-run verifies intact file and downloads nothing
        let second = try await installer.installOrRepair(
            build: build,
            voices: [],
            to: tempDir,
            onProgress: { _ in },
            onLog: { _, _ in }
        )
        #expect(
            second == SophonVerificationSummary(totalFiles: 1, verifiedFiles: 1, repairedFiles: 0))

        // 3. Corrupt file and verify repair restores it
        try Data("corrupted".utf8).write(to: tempDir.appendingPathComponent("PetitPlanet.exe"))
        let third = try await installer.installOrRepair(
            build: build,
            voices: [],
            to: tempDir,
            onProgress: { _ in },
            onLog: { _, _ in }
        )
        #expect(
            third == SophonVerificationSummary(totalFiles: 1, verifiedFiles: 0, repairedFiles: 1))
        let repairedData = try Data(contentsOf: tempDir.appendingPathComponent("PetitPlanet.exe"))
        #expect(repairedData == fullFile)
    }
}

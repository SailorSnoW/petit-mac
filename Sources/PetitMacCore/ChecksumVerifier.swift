import CryptoKit
import Foundation

public enum ChecksumError: LocalizedError, Equatable {
    case fileNotFound(String)
    case mismatch(expected: String, actual: String)

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let path):
            "File not found for SHA-256 verification: \(path)"
        case .mismatch(let expected, let actual):
            "Invalid SHA-256 checksum (expected \(expected.prefix(12))…, got \(actual.prefix(12))…)"
        }
    }
}

internal enum HexEncoder {
    private static let table: [UInt8] = Array("0123456789abcdef".utf8)

    static func encode<Bytes: Sequence>(_ bytes: Bytes) -> String where Bytes.Element == UInt8 {
        var out: [UInt8] = []
        out.reserveCapacity(bytes.underestimatedCount * 2)
        for byte in bytes {
            out.append(table[Int(byte >> 4)])
            out.append(table[Int(byte & 0x0F)])
        }
        return String(decoding: out, as: UTF8.self)
    }
}

public enum ChecksumVerifier {
    private static let chunkSize = 1_048_576

    public static func sha256Hex(of fileURL: URL) throws -> String {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw ChecksumError.fileNotFound(fileURL.path)
        }
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: chunkSize)
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }

        return HexEncoder.encode(hasher.finalize())
    }

    public static func verify(fileURL: URL, expectedSHA256: String) throws {
        let normalizedExpected = expectedSHA256.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let actual = try sha256Hex(of: fileURL)
        guard actual == normalizedExpected else {
            throw ChecksumError.mismatch(expected: normalizedExpected, actual: actual)
        }
    }
}

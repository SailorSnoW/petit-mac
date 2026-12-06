import CryptoKit
import Foundation

public enum ChecksumError: LocalizedError, Equatable {
    case fileNotFound(String)
    case mismatch(expected: String, actual: String)

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let path):
            "Fichier introuvable pour vérification SHA-256 : \(path)"
        case .mismatch(let expected, let actual):
            "Empreinte SHA-256 invalide (attendu \(expected.prefix(12))…, obtenu \(actual.prefix(12))…)"
        }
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

        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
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

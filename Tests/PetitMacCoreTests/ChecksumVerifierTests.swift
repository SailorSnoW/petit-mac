import Foundation
import PetitMacCore
import Testing

@Test
func checksumVerifierMatchesKnownSHA256() throws {
    let tempFile = FileManager.default.temporaryDirectory.appendingPathComponent(
        "petitmac-sha256-\(UUID().uuidString).txt"
    )
    defer { try? FileManager.default.removeItem(at: tempFile) }

    try Data("petit-mac".utf8).write(to: tempFile)

    let digest = try ChecksumVerifier.sha256Hex(of: tempFile)
    #expect(digest.count == 64)
    try ChecksumVerifier.verify(fileURL: tempFile, expectedSHA256: digest.uppercased())

    #expect(throws: ChecksumError.self) {
        try ChecksumVerifier.verify(
            fileURL: tempFile,
            expectedSHA256: String(repeating: "0", count: 64)
        )
    }
}

import Foundation
import PetitMacCore
import Testing

@Suite("Wine Registry Manager")
struct WineRegistryManagerTests {
    @Test("Applies Retina DPI and Windows version while preserving existing registry keys")
    func appliesAndTogglesRetinaModeWhilePreservingKeys() throws {
        let tempPrefix = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-reg-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: tempPrefix, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempPrefix) }

        let userRegURL = WineRegistryManager.userRegistryURL(inPrefix: tempPrefix)
        let initialRegistry = """
            WINE REGISTRY Version 2
            ;; All keys relative to \\\\User\\\\S-1-5-21-0-0-0-1000

            #arch=win64

            [Control Panel\\\\Desktop] 1796605877
            #time=1dd85e7dcaa36e6
            "FontSmoothing"="2"

            [Software\\\\Wine\\\\Fonts] 1796605891
            #time=1dd85e7e4babefa
            "Codepages"="1252,850"
            "LogPixels"=dword:00000060

            [Software\\\\Wine\\\\Mac Driver] 1796605877
            #time=1dd85e7dcaa3f88
            "LeftCommandIsCtrl"="Y"
            "LeftOptionIsAlt"="Y"
            """
        try initialRegistry.write(to: userRegURL, atomically: true, encoding: .utf8)

        #expect(WineRegistryManager.readRetinaMode(prefixURL: tempPrefix) == nil)

        try WineRegistryManager.applyPrefixSettings(
            enableRetinaMode: true,
            windowsVersion: "win11",
            toPrefix: tempPrefix
        )

        #expect(WineRegistryManager.readRetinaMode(prefixURL: tempPrefix) == true)

        let enabledContent = try String(contentsOf: userRegURL, encoding: .utf8)
        #expect(enabledContent.contains(#""FontSmoothing"="2""#))
        #expect(enabledContent.contains(#""LeftCommandIsCtrl"="Y""#))
        #expect(enabledContent.contains(#""RetinaMode"="Y""#))
        #expect(enabledContent.contains(#""LogPixels"=dword:000000c0"#))
        #expect(!enabledContent.contains(#""LogPixels"=dword:00000060"#))
        #expect(enabledContent.contains(#""Version"="win11""#))

        // Disabling Retina Mode resets LogPixels back to 96 DPI (0x60) and sets RetinaMode="N".
        try WineRegistryManager.applyPrefixSettings(
            enableRetinaMode: false,
            windowsVersion: "win11",
            toPrefix: tempPrefix
        )

        #expect(WineRegistryManager.readRetinaMode(prefixURL: tempPrefix) == false)

        let disabledContent = try String(contentsOf: userRegURL, encoding: .utf8)
        #expect(disabledContent.contains(#""RetinaMode"="N""#))
        #expect(disabledContent.contains(#""LogPixels"=dword:00000060"#))
        #expect(!disabledContent.contains(#""LogPixels"=dword:000000c0"#))
    }

    @Test("Throws registryNotFound when user.reg is missing")
    func throwsWhenRegistryMissing() {
        let missingPrefix = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-missing-reg-\(UUID().uuidString)",
            isDirectory: true
        )
        #expect(throws: WineRegistryError.self) {
            try WineRegistryManager.applyPrefixSettings(
                enableRetinaMode: true,
                toPrefix: missingPrefix
            )
        }
    }

    @Test("Preserves CRLF line endings when updating existing registry files")
    func preservesCRLFLineEndings() throws {
        let tempPrefix = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-reg-crlf-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: tempPrefix, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempPrefix) }

        let userRegURL = WineRegistryManager.userRegistryURL(inPrefix: tempPrefix)
        let initial =
            "WINE REGISTRY Version 2\r\n\r\n[Software\\\\Wine\\\\Mac Driver] 1\r\n\"RetinaMode\"=\"N\"\r\n"
        try initial.write(to: userRegURL, atomically: true, encoding: .utf8)

        try WineRegistryManager.applyPrefixSettings(
            enableRetinaMode: true,
            windowsVersion: "win11",
            toPrefix: tempPrefix
        )

        let updated = try String(contentsOf: userRegURL, encoding: .utf8)
        #expect(updated.contains("\r\n"))
        #expect(updated.contains("\"RetinaMode\"=\"Y\"\r\n"))
        #expect(WineRegistryManager.readRetinaMode(prefixURL: tempPrefix) == true)
    }
}

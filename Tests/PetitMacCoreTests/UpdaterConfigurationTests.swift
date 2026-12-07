import Foundation
import Testing

@testable import PetitMacCore

@Suite("SparkleBundleConfiguration")
struct UpdaterConfigurationTests {
    private static let validPublicKey = "/CA2P4Tw2l3zzE6wj6nWgZZhGIiwgAOLAISb4P2s3KI="
    private static let validFeedURL =
        "https://github.com/SailorSnoW/petit-mac/releases/latest/download/appcast.xml"

    @Test("Resolves valid configuration from an .app bundle")
    func resolvesValidAppBundle() {
        let config = SparkleBundleConfiguration.resolve(
            bundleURL: URL(fileURLWithPath: "/Applications/PetitMac.app"),
            infoDictionary: [
                "SUFeedURL": Self.validFeedURL,
                "SUPublicEDKey": Self.validPublicKey,
            ]
        )

        #expect(
            config
                == SparkleBundleConfiguration(
                    feedURL: URL(string: Self.validFeedURL)!,
                    publicEDKey: Self.validPublicKey
                )
        )
    }

    @Test("Returns nil when running outside an .app bundle")
    func returnsNilForNonAppBundle() {
        let config = SparkleBundleConfiguration.resolve(
            bundleURL: URL(fileURLWithPath: "/tmp/.build/debug/PetitMac"),
            infoDictionary: [
                "SUFeedURL": Self.validFeedURL,
                "SUPublicEDKey": Self.validPublicKey,
            ]
        )

        #expect(config == nil)
    }

    @Test("Rejects non-HTTPS feed URLs")
    func rejectsInsecureFeedURL() {
        let config = SparkleBundleConfiguration.resolve(
            bundleURL: URL(fileURLWithPath: "/Applications/PetitMac.app"),
            infoDictionary: [
                "SUFeedURL": "http://example.com/appcast.xml",
                "SUPublicEDKey": Self.validPublicKey,
            ]
        )

        #expect(config == nil)
    }

    @Test("Rejects malformed or wrong-length EdDSA public keys")
    func rejectsInvalidPublicKey() {
        let emptyKey = SparkleBundleConfiguration.resolve(
            bundleURL: URL(fileURLWithPath: "/Applications/PetitMac.app"),
            infoDictionary: [
                "SUFeedURL": Self.validFeedURL,
                "SUPublicEDKey": "   ",
            ]
        )
        let shortKey = SparkleBundleConfiguration.resolve(
            bundleURL: URL(fileURLWithPath: "/Applications/PetitMac.app"),
            infoDictionary: [
                "SUFeedURL": Self.validFeedURL,
                "SUPublicEDKey": "c2hvcnQ=",
            ]
        )

        #expect(emptyKey == nil)
        #expect(shortKey == nil)
    }
}

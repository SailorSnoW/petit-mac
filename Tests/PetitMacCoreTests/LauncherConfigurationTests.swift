import Foundation
import PetitMacCore
import Testing

@Suite("Launcher Configuration & Paths")
struct LauncherConfigurationTests {
    @Test("Pinned upstream artifacts use HTTPS and valid SHA-256 digests")
    func pinnedUpstreamArtifactsUseHTTPSAndValidSHA256() {
        for artifact in [
            LauncherConfiguration.pinnedTemplate,
            LauncherConfiguration.pinnedEngine,
            LauncherConfiguration.pinnedSteamShim,
        ] {
            #expect(artifact.url.scheme == "https")
            #expect(artifact.expectedByteCount > 0)
            #expect(artifact.sha256.count == 64)
            #expect(artifact.sha256.allSatisfy { $0.isHexDigit })
        }
        #expect(LauncherConfiguration.templateLatestReleaseAPIURL.scheme == "https")
    }

    @Test("Abbreviates paths under home directory cleanly")
    func abbreviatePathHandlesHomeBoundaries() {
        let home = URL(fileURLWithPath: "/Users/alice", isDirectory: true)
        #expect(LauncherConfiguration.abbreviatePath("/Users/alice", homeDirectory: home) == "~")
        #expect(
            LauncherConfiguration.abbreviatePath(
                "/Users/alice/Games/Petit Planet",
                homeDirectory: home
            ) == "~/Games/Petit Planet"
        )
        // Must not partially match sibling directories with shared prefix.
        #expect(
            LauncherConfiguration.abbreviatePath("/Users/alice2/Games", homeDirectory: home)
                == "/Users/alice2/Games"
        )
    }
}

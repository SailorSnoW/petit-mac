import Foundation
import PetitMacCore
import Testing

@Test
func defaultConfigurationTargetsHoYoPlayWithMSync() {
    let config = LauncherConfiguration.defaultConfiguration

    #expect(config.wrapperName == "PetitPlanet.app")
    #expect(config.bundleName == "PetitPlanet")
    #expect(config.launcherExecutablePath == "/Program Files/HoYoPlay/launcher.exe")
    #expect(config.enableMSync)
    #expect(!config.enableMetalHUD)
}

@Test
func pinnedUpstreamArtifactsUseHTTPSAndValidSHA256() {
    let config = LauncherConfiguration.defaultConfiguration

    for artifact in [config.templateArtifact, config.engineArtifact, config.winetricksArtifact] {
        #expect(artifact.url.scheme == "https")
        #expect(artifact.expectedByteCount > 0)
        #expect(artifact.sha256.count == 64)
        #expect(artifact.sha256.allSatisfy { $0.isHexDigit })
    }

    #expect(config.hoyoPlayInstallerURL.scheme == "https")
    #expect(config.hoyoPlayPortalURL.scheme == "https")
}

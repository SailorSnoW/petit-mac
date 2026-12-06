import PetitMacCore
import Testing

@Test
func defaultConfigurationTargetsHoYoPlayWithMSync() {
    let config = LauncherConfiguration.defaultConfiguration

    #expect(config.wrapperName == "PetitPlanet.app")
    #expect(config.launcherExecutablePath == "/Program Files/HoYoPlay/launcher.exe")
    #expect(config.enableMSync)
    #expect(!config.enableMetalHUD)
}

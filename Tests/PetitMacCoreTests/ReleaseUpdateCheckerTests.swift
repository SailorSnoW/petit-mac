import Foundation
import PetitMacCore
import Testing

@Test
func releaseUpdateCheckerSelectsHighestVersionEngineWithSHA256() throws {
    let payload = """
        {
          "assets": [
            {
              "name": "WS12WineSikarugir10.0_8.tar.xz",
              "size": 166321980,
              "digest": "sha256:2a6bcf2a3bf13cddf825599b6bc1e3659cbf71e1282c6d77141a92f6ac8d4c68",
              "browser_download_url": "https://github.com/Sikarugir-App/Engines/releases/download/v1.0/WS12WineSikarugir10.0_8.tar.xz"
            },
            {
              "name": "WS12WineSikarugir11.0_1.tar.xz",
              "size": 167322744,
              "digest": "sha256:67e29fb3d74f363af39c69ba11f9b13a79812c5db07cf4748672658e4a200a0e",
              "browser_download_url": "https://github.com/Sikarugir-App/Engines/releases/download/v1.0/WS12WineSikarugir11.0_1.tar.xz"
            },
            {
              "name": "WS12WineSikarugir11.0_2.tar.xz",
              "size": 168000000,
              "digest": "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
              "browser_download_url": "https://github.com/Sikarugir-App/Engines/releases/download/v1.0/WS12WineSikarugir11.0_2.tar.xz"
            }
          ]
        }
        """

    let latest = try ReleaseUpdateChecker.parseLatestEngineAsset(from: Data(payload.utf8))
    #expect(latest.version == "11.0_2")
    #expect(latest.sha256 == String(repeating: "a", count: 64))

    #expect(
        ReleaseUpdateChecker.isRemoteVersionNewer(
            remoteVersion: "11.0_2",
            installedWineVersion: "wine sikarugir 11.0 (revision 1)",
            fallbackVersion: "11.0_1"
        )
    )
    #expect(
        !ReleaseUpdateChecker.isRemoteVersionNewer(
            remoteVersion: "11.0_1",
            installedWineVersion: "wine sikarugir 11.0 (revision 1)",
            fallbackVersion: "11.0_1"
        )
    )
}

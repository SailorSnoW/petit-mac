import Foundation
import Testing

@testable import PetitMacCore

private struct StubHTTPFetcher: HTTPDataFetching {
    let responses: [String: (Data, Int)]

    func data(from url: URL) async throws -> (Data, Int) {
        if let exact = responses[url.absoluteString] {
            return exact
        }
        for (key, value) in responses where url.absoluteString.contains(key) {
            return value
        }
        return (Data(), 404)
    }
}

@Suite("HoYoPlay Service")
struct HoYoPlayServiceTests {
    @Test("Allows only HTTPS hoyoverse.com asset hosts")
    func assetURLPolicy() {
        #expect(
            HoYoPlayService.isAllowedAssetURL(
                URL(string: "https://launcher-webstatic.hoyoverse.com/a/bg.webp")!
            )
        )
        #expect(
            !HoYoPlayService.isAllowedAssetURL(
                URL(string: "http://launcher-webstatic.hoyoverse.com/a/bg.webp")!
            )
        )
        #expect(
            !HoYoPlayService.isAllowedAssetURL(
                URL(string: "https://evil-hoyoverse.com.example/bg.webp")!
            )
        )
    }

    @Test("Refreshes and caches Petit Planet artwork, posts, and Sophon branch metadata")
    func refreshAndCacheSnapshot() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-hoyoplay-tests-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let basicInfoJSON = """
            {
              "retcode": 0,
              "data": {
                "game_info_list": [
                  {
                    "game": { "id": "viiywh5G2H", "biz": "hyg_global" },
                    "backgrounds": [
                      {
                        "id": "bg1",
                        "background": { "url": "https://launcher-webstatic.hoyoverse.com/bg.webp", "link": "" },
                        "video": { "url": "https://launcher-webstatic.hoyoverse.com/bg.webm" },
                        "theme": { "url": "https://launcher-webstatic.hoyoverse.com/theme.webp", "link": "" },
                        "icon": {
                          "url": "https://launcher-webstatic.hoyoverse.com/highlights.png",
                          "link": "https://planet.hoyoverse.com/"
                        }
                      }
                    ]
                  }
                ]
              }
            }
            """

        let gamesJSON = """
            {
              "retcode": 0,
              "data": {
                "games": [
                  {
                    "id": "viiywh5G2H",
                    "biz": "hyg_global",
                    "display": {
                      "name": "Petit Planet",
                      "introduction": "A cozy galactic life sim.",
                      "background": { "url": "https://launcher-webstatic.hoyoverse.com/bg.webp" },
                      "logo": { "url": "https://launcher-webstatic.hoyoverse.com/logo.png" },
                      "top_left_logo": { "url": "https://launcher-webstatic.hoyoverse.com/logo.png" }
                    }
                  }
                ]
              }
            }
            """

        let contentJSON = """
            {
              "retcode": 0,
              "data": {
                "content": {
                  "posts": [
                    {
                      "id": "p1",
                      "type": "POST_TYPE_ANNOUNCE",
                      "title": "Petit Planet Official Launch FAQ",
                      "link": "https://www.hoyolab.com/article/47616708",
                      "date": "12/01"
                    }
                  ],
                  "social_media_list": [
                    {
                      "id": "s1",
                      "icon": { "url": "", "link": "https://discord.com/invite/petitplanetofficial" }
                    },
                    {
                      "id": "s2",
                      "icon": { "url": "", "link": "https://www.instagram.com/petitplanetgame" }
                    },
                    {
                      "id": "s3",
                      "icon": { "url": "", "link": "https://www.youtube.com/@PetitPlanetGame" }
                    },
                    {
                      "id": "s4",
                      "icon": { "url": "", "link": "https://youtu.be/duplicate-youtube" }
                    }
                  ]
                }
              }
            }
            """

        let branchesJSON = """
            {
              "retcode": 0,
              "data": {
                "game_branches": [
                  {
                    "game": { "id": "viiywh5G2H", "biz": "hyg_global" },
                    "main": {
                      "package_id": "vW3pGuqDaE",
                      "branch": "main",
                      "password": "secret",
                      "tag": "1.0.0",
                      "categories": [
                        { "matching_field": "game", "type": "CATEGORY_TYPE_RESOURCE" },
                        { "matching_field": "en-us", "type": "CATEGORY_TYPE_AUDIO" },
                        { "matching_field": "ja-jp", "type": "CATEGORY_TYPE_AUDIO" }
                      ]
                    }
                  }
                ]
              }
            }
            """

        let fakeImage = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A])
        let fetcher = StubHTTPFetcher(responses: [
            "getAllGameBasicInfo": (Data(basicInfoJSON.utf8), 200),
            "getGames": (Data(gamesJSON.utf8), 200),
            "getGameContent": (Data(contentJSON.utf8), 200),
            "getGameBranches": (Data(branchesJSON.utf8), 200),
            "bg.webp": (fakeImage, 200),
            "bg.webm": (Data([0x1A, 0x45, 0xDF, 0xA3]), 200),
            "theme.webp": (fakeImage, 200),
            "logo.png": (fakeImage, 200),
            "highlights.png": (fakeImage, 200),
        ])

        let service = HoYoPlayService(cacheDirectory: tempDir, fetcher: fetcher)
        let refreshed = await service.refresh(force: true)

        #expect(refreshed != nil)
        #expect(refreshed?.snapshot.gameTitle == "Petit Planet")
        #expect(refreshed?.backgroundURL != nil)
        #expect(refreshed?.videoURL?.pathExtension == "webm")
        #expect(refreshed?.snapshot.hasVideoBackground == true)
        #expect(refreshed?.themeURL != nil)
        #expect(refreshed?.snapshot.posts.count == 1)
        #expect(refreshed?.snapshot.posts.first?.category == "Notice")
        #expect(
            refreshed?.snapshot.socialLinks.map(\.label) == ["Discord", "Instagram", "YouTube"])
        #expect(refreshed?.snapshot.branchInfo?.tag == "1.0.0")
        #expect(refreshed?.snapshot.branchInfo?.voiceCodes == ["en-us", "ja-jp"])

        // Offline service reads the persisted snapshot immediately.
        let offlineService = HoYoPlayService(
            cacheDirectory: tempDir,
            fetcher: StubHTTPFetcher(responses: [:])
        )
        let cached = await offlineService.loadCached()
        #expect(cached?.snapshot.branchInfo?.tag == "1.0.0")
        #expect(cached?.backgroundURL != nil)
    }

    @Test("Normalizes and deduplicates legacy cached social links on load")
    func normalizesLegacyCachedSocialLinks() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-hoyoplay-legacy-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let legacySnapshot = HoYoPlaySnapshot(
            socialLinks: [
                HoYoPlaySocialLink(
                    id: "1", label: "HoYoLAB", symbolName: "globe",
                    link: URL(string: "https://www.hoyolab.com/circles/10/")!),
                HoYoPlaySocialLink(
                    id: "2", label: "Community", symbolName: "link",
                    link: URL(string: "https://www.instagram.com/petitplanetgame")!),
                HoYoPlaySocialLink(
                    id: "3", label: "Community", symbolName: "link",
                    link: URL(string: "https://www.facebook.com/PetitPlanetGame")!),
                HoYoPlaySocialLink(
                    id: "4", label: "Discord", symbolName: "bubble.left.and.bubble.right",
                    link: URL(string: "https://discord.com/invite/petitplanetofficial")!),
                HoYoPlaySocialLink(
                    id: "5", label: "X", symbolName: "at",
                    link: URL(string: "https://x.com/PetitPlanetGame")!),
                HoYoPlaySocialLink(
                    id: "6", label: "YouTube", symbolName: "play.rectangle",
                    link: URL(string: "https://www.youtube.com/@PetitPlanetGame")!),
            ]
        )
        let data = try JSONEncoder().encode(legacySnapshot)
        try data.write(to: tempDir.appendingPathComponent("snapshot.json"))

        let service = HoYoPlayService(
            cacheDirectory: tempDir,
            fetcher: StubHTTPFetcher(responses: [:])
        )
        let loaded = await service.loadCached()
        #expect(
            loaded?.snapshot.socialLinks.map(\.label)
                == ["HoYoLAB", "Instagram", "Facebook", "Discord", "X"]
        )
    }

    @Test("Clears stale video/theme/highlights and prunes orphaned media files on patch change")
    func clearsRemovedMediaAndPrunesOrphanedCacheFiles() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "petitmac-hoyoplay-prune-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let patch1BasicInfo = """
            {
              "retcode": 0,
              "data": {
                "game_info_list": [
                  {
                    "game": { "id": "viiywh5G2H", "biz": "hyg_global" },
                    "backgrounds": [
                      {
                        "id": "bg1",
                        "background": { "url": "https://launcher-webstatic.hoyoverse.com/v1-bg.webp" },
                        "video": { "url": "https://launcher-webstatic.hoyoverse.com/v1-bg.webm" },
                        "theme": { "url": "https://launcher-webstatic.hoyoverse.com/v1-theme.webp" },
                        "icon": { "link": "https://planet.hoyoverse.com/v1" }
                      }
                    ]
                  }
                ]
              }
            }
            """

        let patch2BasicInfo = """
            {
              "retcode": 0,
              "data": {
                "game_info_list": [
                  {
                    "game": { "id": "viiywh5G2H", "biz": "hyg_global" },
                    "backgrounds": [
                      {
                        "id": "bg2",
                        "background": { "url": "https://launcher-webstatic.hoyoverse.com/v2-bg.webp" }
                      }
                    ]
                  }
                ]
              }
            }
            """

        let fakeImage = Data([0x89, 0x50, 0x4E, 0x47])
        let fakeVideo = Data([0x1A, 0x45, 0xDF, 0xA3])

        let serviceV1 = HoYoPlayService(
            cacheDirectory: tempDir,
            fetcher: StubHTTPFetcher(responses: [
                "getAllGameBasicInfo": (Data(patch1BasicInfo.utf8), 200),
                "v1-bg.webp": (fakeImage, 200),
                "v1-bg.webm": (fakeVideo, 200),
                "v1-theme.webp": (fakeImage, 200),
            ])
        )
        let assetsV1 = try #require(await serviceV1.refresh(force: true))
        let oldBgURL = try #require(assetsV1.backgroundURL)
        let oldVideoURL = try #require(assetsV1.videoURL)
        let oldThemeURL = try #require(assetsV1.themeURL)
        #expect(assetsV1.snapshot.highlights != nil)

        // Patch 2 removes video, theme, and highlights, and swaps the background image.
        let serviceV2 = HoYoPlayService(
            cacheDirectory: tempDir,
            fetcher: StubHTTPFetcher(responses: [
                "getAllGameBasicInfo": (Data(patch2BasicInfo.utf8), 200),
                "v2-bg.webp": (fakeImage, 200),
            ])
        )
        let assetsV2 = try #require(await serviceV2.refresh(force: true))
        #expect(assetsV2.snapshot.hasVideoBackground == false)
        #expect(assetsV2.snapshot.videoFilename == nil)
        #expect(assetsV2.videoURL == nil)
        #expect(assetsV2.snapshot.themeFilename == nil)
        #expect(assetsV2.themeURL == nil)
        #expect(assetsV2.snapshot.highlights == nil)
        #expect(assetsV2.backgroundURL != nil)
        #expect(assetsV2.backgroundURL != oldBgURL)

        // Old unreferenced media files should be removed from cache.
        let fm = FileManager.default
        #expect(!fm.fileExists(atPath: oldBgURL.path))
        #expect(!fm.fileExists(atPath: oldVideoURL.path))
        #expect(!fm.fileExists(atPath: oldThemeURL.path))
    }
}

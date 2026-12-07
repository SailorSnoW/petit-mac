import CryptoKit
import Foundation

public struct HoYoPlayPost: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let category: String
    public let title: String
    public let date: String
    public let link: URL?

    public init(id: String, category: String, title: String, date: String, link: URL?) {
        self.id = id
        self.category = category
        self.title = title
        self.date = date
        self.link = link
    }
}

public struct HoYoPlaySocialLink: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let label: String
    public let symbolName: String
    public let link: URL

    public init(id: String, label: String, symbolName: String, link: URL) {
        self.id = id
        self.label = label
        self.symbolName = symbolName
        self.link = link
    }

    public static func presentation(for url: URL) -> (label: String, symbolName: String) {
        let host = (url.host ?? "").lowercased()
        if host.contains("hoyolab") {
            return ("HoYoLAB", "globe")
        }
        if host.contains("discord") {
            return ("Discord", "bubble.left.and.bubble.right")
        }
        if host.contains("x.com") || host.contains("twitter") {
            return ("X", "at")
        }
        if host.contains("youtube") || host.contains("youtu.be") {
            return ("YouTube", "play.rectangle")
        }
        if host.contains("instagram") {
            return ("Instagram", "camera")
        }
        if host.contains("facebook") {
            return ("Facebook", "person.2")
        }
        if host.contains("tiktok") {
            return ("TikTok", "music.note")
        }
        if host.contains("reddit") {
            return ("Reddit", "text.bubble")
        }
        return ("Community", "link")
    }

    public static func normalize(_ links: [HoYoPlaySocialLink], maxCount: Int = 5)
        -> [HoYoPlaySocialLink]
    {
        var seenLabels: Set<String> = []
        var result: [HoYoPlaySocialLink] = []
        for item in links {
            let presentation = presentation(for: item.link)
            guard seenLabels.insert(presentation.label).inserted else { continue }
            result.append(
                HoYoPlaySocialLink(
                    id: item.id,
                    label: presentation.label,
                    symbolName: presentation.symbolName,
                    link: item.link
                )
            )
            if result.count == maxCount {
                break
            }
        }
        return result
    }
}

public struct HoYoPlayBranchInfo: Codable, Equatable, Sendable {
    public let packageID: String
    public let branch: String
    public let password: String
    public let tag: String
    public let voiceCodes: [String]

    public init(
        packageID: String,
        branch: String,
        password: String,
        tag: String,
        voiceCodes: [String]
    ) {
        self.packageID = packageID
        self.branch = branch
        self.password = password
        self.tag = tag
        self.voiceCodes = voiceCodes
    }
}

public struct HoYoPlayHighlights: Codable, Equatable, Sendable {
    public let link: URL

    public init(link: URL) {
        self.link = link
    }
}

public struct HoYoPlaySnapshot: Codable, Equatable, Sendable {
    public let fetchedAt: Date
    public let gameTitle: String
    public let introduction: String?
    public let backgroundFilename: String?
    public let videoFilename: String?
    public let hasVideoBackground: Bool?
    public let themeFilename: String?
    public let logoFilename: String?
    public let highlights: HoYoPlayHighlights?
    public let posts: [HoYoPlayPost]
    public let socialLinks: [HoYoPlaySocialLink]
    public let branchInfo: HoYoPlayBranchInfo?

    public init(
        fetchedAt: Date = Date(),
        gameTitle: String = "Petit Planet",
        introduction: String? = nil,
        backgroundFilename: String? = nil,
        videoFilename: String? = nil,
        hasVideoBackground: Bool? = nil,
        themeFilename: String? = nil,
        logoFilename: String? = nil,
        highlights: HoYoPlayHighlights? = nil,
        posts: [HoYoPlayPost] = [],
        socialLinks: [HoYoPlaySocialLink] = [],
        branchInfo: HoYoPlayBranchInfo? = nil
    ) {
        self.fetchedAt = fetchedAt
        self.gameTitle = gameTitle
        self.introduction = introduction
        self.backgroundFilename = backgroundFilename
        self.videoFilename = videoFilename
        self.hasVideoBackground = hasVideoBackground
        self.themeFilename = themeFilename
        self.logoFilename = logoFilename
        self.highlights = highlights
        self.posts = posts
        self.socialLinks = socialLinks
        self.branchInfo = branchInfo
    }

    public func isFresh(at now: Date, ttl: TimeInterval = 6 * 3600) -> Bool {
        now.timeIntervalSince(fetchedAt) >= 0 && now.timeIntervalSince(fetchedAt) < ttl
    }
}

public struct ResolvedHoYoPlayAssets: Equatable, Sendable {
    public let snapshot: HoYoPlaySnapshot
    public let backgroundURL: URL?
    public let videoURL: URL?
    public let themeURL: URL?
    public let logoURL: URL?

    public init(
        snapshot: HoYoPlaySnapshot,
        cacheDirectory: URL
    ) {
        self.snapshot = snapshot
        let fileManager = FileManager.default
        func existingFile(_ filename: String?) -> URL? {
            guard let filename, !filename.isEmpty else { return nil }
            let url = cacheDirectory.appendingPathComponent(filename)
            return fileManager.fileExists(atPath: url.path) ? url : nil
        }
        self.backgroundURL = existingFile(snapshot.backgroundFilename)
        self.videoURL =
            snapshot.hasVideoBackground == false ? nil : existingFile(snapshot.videoFilename)
        self.themeURL = existingFile(snapshot.themeFilename)
        self.logoURL = existingFile(snapshot.logoFilename)
    }
}

public protocol HTTPDataFetching: Sendable {
    func data(from url: URL) async throws -> (Data, Int)
}

public struct URLSessionHTTPFetcher: HTTPDataFetching {
    private let session: URLSession

    public init(timeoutInterval: TimeInterval = 30) {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = timeoutInterval
        config.timeoutIntervalForResource = max(timeoutInterval * 4, 120)
        self.session = URLSession(configuration: config)
    }

    public func data(from url: URL) async throws -> (Data, Int) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DownloadError.invalidHTTPResponse(statusCode: -1)
        }
        return (data, httpResponse.statusCode)
    }
}

public actor HoYoPlayService {
    public static let launcherID = "VYTpXlbWo8"
    public static let petitPlanetGameID = "viiywh5G2H"
    public static let petitPlanetBiz = "hyg_global"
    public static let apiHost = "sg-hyp-api.hoyoverse.com"

    private static let allowedAssetDomainSuffix = "hoyoverse.com"
    private static let maxJSONBytes = 4 * 1024 * 1024
    private static let maxImageBytes = 20 * 1024 * 1024
    private static let maxVideoBytes = 64 * 1024 * 1024
    private static let cacheTTL: TimeInterval = 6 * 3600

    public nonisolated let cacheDirectory: URL
    private let fetcher: any HTTPDataFetching
    private let now: @Sendable () -> Date

    public init(
        cacheDirectory: URL = LauncherConfiguration.hoYoPlayCacheDirectoryURL(),
        fetcher: any HTTPDataFetching = URLSessionHTTPFetcher(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.cacheDirectory = cacheDirectory
        self.fetcher = fetcher
        self.now = now
    }

    public func loadCached() -> ResolvedHoYoPlayAssets? {
        let indexURL = cacheDirectory.appendingPathComponent("snapshot.json")
        guard let data = try? Data(contentsOf: indexURL),
            let decoded = try? JSONDecoder().decode(HoYoPlaySnapshot.self, from: data)
        else {
            return nil
        }
        let normalizedLinks = HoYoPlaySocialLink.normalize(decoded.socialLinks)
        let snapshot =
            normalizedLinks == decoded.socialLinks
            ? decoded
            : HoYoPlaySnapshot(
                fetchedAt: decoded.fetchedAt,
                gameTitle: decoded.gameTitle,
                introduction: decoded.introduction,
                backgroundFilename: decoded.backgroundFilename,
                videoFilename: decoded.videoFilename,
                hasVideoBackground: decoded.hasVideoBackground,
                themeFilename: decoded.themeFilename,
                logoFilename: decoded.logoFilename,
                highlights: decoded.highlights,
                posts: decoded.posts,
                socialLinks: normalizedLinks,
                branchInfo: decoded.branchInfo
            )
        return ResolvedHoYoPlayAssets(snapshot: snapshot, cacheDirectory: cacheDirectory)
    }

    public func refresh(force: Bool = false) async -> ResolvedHoYoPlayAssets? {
        let cached = loadCached()
        let videoCacheSatisfied =
            cached?.snapshot.hasVideoBackground == false
            || (cached?.snapshot.hasVideoBackground == true && cached?.videoURL != nil)
        if !force, let cached, cached.snapshot.isFresh(at: now(), ttl: Self.cacheTTL),
            cached.backgroundURL != nil, cached.snapshot.branchInfo != nil, videoCacheSatisfied
        {
            return cached
        }

        do {
            try FileManager.default.createDirectory(
                at: cacheDirectory,
                withIntermediateDirectories: true
            )
        } catch {
            return cached
        }

        async let basicInfoData = fetchJSON(endpoint: "getAllGameBasicInfo", includeGameID: true)
        async let gamesData = fetchJSON(endpoint: "getGames", includeGameID: false)
        async let contentData = fetchJSON(endpoint: "getGameContent", includeGameID: true)
        async let branchesData = fetchBranchesJSON()

        let basicInfo = await basicInfoData.flatMap { Self.parseBasicInfo($0) }
        let gameDisplay = await gamesData.flatMap { Self.parseGameDisplay($0) }
        let content = await contentData.flatMap { Self.parseGameContent($0) }
        let branchInfo = await branchesData.flatMap { Self.parseBranchInfo($0) }

        if basicInfo == nil && gameDisplay == nil && content == nil && branchInfo == nil {
            return cached
        }

        let previous = cached?.snapshot

        let backgroundSourceURL = basicInfo?.backgroundURL ?? gameDisplay?.backgroundURL
        let logoSourceURL = gameDisplay?.topLeftLogoURL ?? gameDisplay?.logoURL

        async let fetchedBackground = cacheAsset(
            from: backgroundSourceURL,
            prefix: "bg",
            maxBytes: Self.maxImageBytes
        )
        async let fetchedVideo = cacheAsset(
            from: basicInfo?.videoURL,
            prefix: "video",
            maxBytes: Self.maxVideoBytes
        )
        async let fetchedTheme = cacheAsset(
            from: basicInfo?.themeURL,
            prefix: "theme",
            maxBytes: Self.maxImageBytes
        )
        async let fetchedLogo = cacheAsset(
            from: logoSourceURL,
            prefix: "logo",
            maxBytes: Self.maxImageBytes
        )

        let backgroundFilename = await fetchedBackground ?? previous?.backgroundFilename
        let videoResult = await fetchedVideo
        let themeResult = await fetchedTheme
        let logoResult = await fetchedLogo

        let videoFilename: String? =
            if let basicInfo {
                basicInfo.videoURL == nil ? nil : (videoResult ?? previous?.videoFilename)
            } else {
                videoResult ?? previous?.videoFilename
            }
        let hasVideoBackground: Bool? =
            if let basicInfo {
                basicInfo.videoURL != nil
            } else {
                previous?.hasVideoBackground
            }
        let themeFilename: String? =
            if let basicInfo {
                basicInfo.themeURL == nil ? nil : (themeResult ?? previous?.themeFilename)
            } else {
                themeResult ?? previous?.themeFilename
            }
        let logoFilename = logoResult ?? previous?.logoFilename
        let highlights: HoYoPlayHighlights? =
            if let basicInfo {
                basicInfo.highlightsLink.map(HoYoPlayHighlights.init(link:))
            } else {
                previous?.highlights
            }

        let snapshot = HoYoPlaySnapshot(
            fetchedAt: now(),
            gameTitle: gameDisplay?.name ?? previous?.gameTitle ?? "Petit Planet",
            introduction: gameDisplay?.introduction ?? previous?.introduction,
            backgroundFilename: backgroundFilename,
            videoFilename: videoFilename,
            hasVideoBackground: hasVideoBackground,
            themeFilename: themeFilename,
            logoFilename: logoFilename,
            highlights: highlights,
            posts: content?.posts ?? previous?.posts ?? [],
            socialLinks: content?.socialLinks ?? previous?.socialLinks ?? [],
            branchInfo: branchInfo ?? previous?.branchInfo
        )

        if let encoded = try? JSONEncoder().encode(snapshot) {
            let indexURL = cacheDirectory.appendingPathComponent("snapshot.json")
            try? encoded.write(to: indexURL, options: .atomic)
        }

        pruneOrphanedMediaFiles(keeping: snapshot)

        return ResolvedHoYoPlayAssets(snapshot: snapshot, cacheDirectory: cacheDirectory)
    }

    public func fetchLatestBranchInfo() async -> HoYoPlayBranchInfo? {
        guard let data = await fetchBranchesJSON() else { return nil }
        return Self.parseBranchInfo(data)
    }

    public static func apiURL(endpoint: String, includeGameID: Bool) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = apiHost
        components.path = "/hyp/hyp-connect/api/\(endpoint)"
        var queryItems = [
            URLQueryItem(name: "launcher_id", value: launcherID),
            URLQueryItem(name: "language", value: "en-us"),
        ]
        if includeGameID {
            queryItems.append(URLQueryItem(name: "game_id", value: petitPlanetGameID))
        }
        components.queryItems = queryItems
        return components.url!
    }

    public static func branchesURL() -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = apiHost
        components.path = "/hyp/hyp-connect/api/getGameBranches"
        components.queryItems = [
            URLQueryItem(name: "launcher_id", value: launcherID),
            URLQueryItem(name: "game_ids[]", value: petitPlanetGameID),
        ]
        return components.url!
    }

    public static func isAllowedAssetURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
            let host = url.host?.lowercased(),
            !host.isEmpty
        else {
            return false
        }
        return host == allowedAssetDomainSuffix || host.hasSuffix("." + allowedAssetDomainSuffix)
    }

    public static func sanitizeBrowserLink(_ raw: String?) -> URL? {
        guard let raw, !raw.isEmpty, raw.utf8.count <= 4096,
            let url = URL(string: raw),
            url.scheme?.lowercased() == "https",
            let host = url.host, !host.isEmpty,
            url.user == nil, url.password == nil
        else {
            return nil
        }
        return url
    }

    private func fetchJSON(endpoint: String, includeGameID: Bool) async -> Data? {
        let url = Self.apiURL(endpoint: endpoint, includeGameID: includeGameID)
        return await fetchBounded(url: url, maxBytes: Self.maxJSONBytes)
    }

    private func fetchBranchesJSON() async -> Data? {
        await fetchBounded(url: Self.branchesURL(), maxBytes: Self.maxJSONBytes)
    }

    private func fetchBounded(url: URL, maxBytes: Int) async -> Data? {
        guard let (data, status) = try? await fetcher.data(from: url),
            status == 200,
            !data.isEmpty,
            data.count <= maxBytes
        else {
            return nil
        }
        return data
    }

    private func cacheAsset(from url: URL?, prefix: String, maxBytes: Int) async -> String? {
        guard let url, Self.isAllowedAssetURL(url) else { return nil }
        let ext = sanitizedMediaExtension(for: url)
        let hash = shortHash(url.absoluteString)
        let filename = "\(prefix)-\(hash).\(ext)"
        let destination = cacheDirectory.appendingPathComponent(filename)

        if FileManager.default.fileExists(atPath: destination.path) {
            return filename
        }

        guard let data = await fetchBounded(url: url, maxBytes: maxBytes) else {
            return nil
        }

        do {
            try data.write(to: destination, options: .atomic)
            return filename
        } catch {
            return nil
        }
    }

    private func pruneOrphanedMediaFiles(keeping snapshot: HoYoPlaySnapshot) {
        let activeFiles = Set(
            [
                snapshot.backgroundFilename,
                snapshot.videoFilename,
                snapshot.themeFilename,
                snapshot.logoFilename,
            ].compactMap { $0 }
        )
        let managedPrefixes = ["bg-", "video-", "theme-", "logo-"]
        let fileManager = FileManager.default
        guard
            let entries = try? fileManager.contentsOfDirectory(
                at: cacheDirectory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
        else {
            return
        }
        for url in entries {
            let name = url.lastPathComponent
            guard managedPrefixes.contains(where: { name.hasPrefix($0) }),
                !activeFiles.contains(name)
            else {
                continue
            }
            try? fileManager.removeItem(at: url)
        }
    }

    private func sanitizedMediaExtension(for url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "webp", "png", "jpg", "jpeg", "webm", "mp4":
            return ext
        default:
            return "bin"
        }
    }

    private func shortHash(_ string: String) -> String {
        let digest = SHA256.hash(data: Data(string.utf8))
        return HexEncoder.encode(digest.prefix(8))
    }

    // MARK: - JSON Parsing

    struct ParsedBasicInfo {
        let backgroundURL: URL?
        let videoURL: URL?
        let themeURL: URL?
        let highlightsLink: URL?
    }

    struct ParsedGameDisplay {
        let name: String
        let introduction: String?
        let backgroundURL: URL?
        let logoURL: URL?
        let topLeftLogoURL: URL?
    }

    struct ParsedContent {
        let posts: [HoYoPlayPost]
        let socialLinks: [HoYoPlaySocialLink]
    }

    static func parseBasicInfo(_ data: Data) -> ParsedBasicInfo? {
        guard
            let envelope = try? JSONDecoder().decode(
                APIEnvelope<BasicInfoPayload>.self, from: data),
            envelope.retcode == 0
        else {
            return nil
        }

        let entry =
            envelope.data.game_info_list.first(where: {
                $0.game.id == petitPlanetGameID || $0.game.biz == petitPlanetBiz
            }) ?? envelope.data.game_info_list.first

        guard let background = entry?.backgrounds.first else {
            return nil
        }

        return ParsedBasicInfo(
            backgroundURL: background.background?.url.flatMap(URL.init(string:)),
            videoURL: background.video?.url.flatMap(URL.init(string:)),
            themeURL: background.theme?.url.flatMap(URL.init(string:)),
            highlightsLink: sanitizeBrowserLink(background.icon?.link)
        )
    }

    static func parseGameDisplay(_ data: Data) -> ParsedGameDisplay? {
        guard
            let envelope = try? JSONDecoder().decode(APIEnvelope<GamesPayload>.self, from: data),
            envelope.retcode == 0
        else {
            return nil
        }

        guard
            let game = envelope.data.games.first(where: {
                $0.id == petitPlanetGameID || $0.biz == petitPlanetBiz
            })
        else {
            return nil
        }

        let display = game.display
        return ParsedGameDisplay(
            name: display.name.isEmpty ? "Petit Planet" : display.name,
            introduction: display.introduction?.isEmpty == false ? display.introduction : nil,
            backgroundURL: display.background?.url.flatMap(URL.init(string:)),
            logoURL: display.logo?.url.flatMap(URL.init(string:)),
            topLeftLogoURL: display.top_left_logo?.url.flatMap(URL.init(string:))
        )
    }

    static func parseGameContent(_ data: Data) -> ParsedContent? {
        guard
            let envelope = try? JSONDecoder().decode(APIEnvelope<ContentPayload>.self, from: data),
            envelope.retcode == 0
        else {
            return nil
        }

        let content = envelope.data.content
        let posts: [HoYoPlayPost] = content.posts.prefix(8).map { post in
            let category =
                switch post.type {
                case "POST_TYPE_ACTIVITY":
                    "Event"
                case "POST_TYPE_ANNOUNCE":
                    "Notice"
                case "POST_TYPE_INFO":
                    "Info"
                default:
                    "News"
                }
            return HoYoPlayPost(
                id: post.id,
                category: category,
                title: post.title,
                date: post.date,
                link: sanitizeBrowserLink(post.link)
            )
        }

        let rawSocialLinks: [HoYoPlaySocialLink] = (content.social_media_list ?? []).compactMap {
            item in
            guard let url = sanitizeBrowserLink(item.icon?.link) else { return nil }
            let presentation = HoYoPlaySocialLink.presentation(for: url)
            return HoYoPlaySocialLink(
                id: item.id,
                label: presentation.label,
                symbolName: presentation.symbolName,
                link: url
            )
        }
        let socialLinks = HoYoPlaySocialLink.normalize(rawSocialLinks)

        return ParsedContent(posts: posts, socialLinks: socialLinks)
    }

    static func parseBranchInfo(_ data: Data) -> HoYoPlayBranchInfo? {
        guard
            let envelope = try? JSONDecoder().decode(APIEnvelope<BranchesPayload>.self, from: data),
            envelope.retcode == 0,
            let entry = envelope.data.game_branches.first(where: {
                $0.game.id == petitPlanetGameID || $0.game.biz == petitPlanetBiz
            }),
            let main = entry.main
        else {
            return nil
        }

        let voices = main.categories
            .filter { $0.type == "CATEGORY_TYPE_AUDIO" }
            .map(\.matching_field)

        return HoYoPlayBranchInfo(
            packageID: main.package_id,
            branch: main.branch,
            password: main.password,
            tag: main.tag,
            voiceCodes: voices
        )
    }
}

private struct APIEnvelope<T: Decodable>: Decodable {
    let retcode: Int
    let data: T
}

private struct APIGameRef: Decodable {
    let id: String
    let biz: String
}

private struct APILinkedImage: Decodable {
    let url: String?
    let link: String?
}

private struct APIVideoAsset: Decodable {
    let url: String?
}

private struct BasicInfoPayload: Decodable {
    struct Entry: Decodable {
        struct Background: Decodable {
            let id: String
            let background: APILinkedImage?
            let icon: APILinkedImage?
            let video: APIVideoAsset?
            let theme: APILinkedImage?
        }
        let game: APIGameRef
        let backgrounds: [Background]
    }
    let game_info_list: [Entry]
}

private struct GamesPayload: Decodable {
    struct GameItem: Decodable {
        struct Display: Decodable {
            let name: String
            let introduction: String?
            let background: APILinkedImage?
            let logo: APILinkedImage?
            let top_left_logo: APILinkedImage?
        }
        let id: String
        let biz: String
        let display: Display
    }
    let games: [GameItem]
}

private struct ContentPayload: Decodable {
    struct Content: Decodable {
        struct Post: Decodable {
            let id: String
            let type: String
            let title: String
            let link: String?
            let date: String
        }
        struct SocialMedia: Decodable {
            let id: String
            let icon: APILinkedImage?
        }
        let posts: [Post]
        let social_media_list: [SocialMedia]?
    }
    let content: Content
}

private struct BranchesPayload: Decodable {
    struct BranchEntry: Decodable {
        struct Branch: Decodable {
            struct Category: Decodable {
                let matching_field: String
                let type: String
            }
            let package_id: String
            let branch: String
            let password: String
            let tag: String
            let categories: [Category]
        }
        let game: APIGameRef
        let main: Branch?
    }
    let game_branches: [BranchEntry]
}

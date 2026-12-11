import Foundation

public enum TemplateResolutionError: LocalizedError, Equatable {
    case invalidHTTPResponse(statusCode: Int)
    case noVerifiedTemplateAsset

    public var errorDescription: String? {
        switch self {
        case .invalidHTTPResponse(let statusCode):
            "Could not query the latest Sikarugir Template release on GitHub (HTTP \(statusCode))."
        case .noVerifiedTemplateAsset:
            "No SHA-256 verified Sikarugir Template archive was found in the latest GitHub release."
        }
    }
}

public protocol TemplateArtifactResolving: Sendable {
    func resolveLatestTemplate(minimumVersion: String) async throws -> UpstreamArtifact
}

public struct GitHubTemplateArtifactResolver: TemplateArtifactResolving, Sendable {
    public let releaseAPIURL: URL
    private let fetchData: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public init(
        releaseAPIURL: URL = LauncherConfiguration.templateLatestReleaseAPIURL,
        fetchData: (@Sendable (URLRequest) async throws -> (Data, URLResponse))? = nil
    ) {
        self.releaseAPIURL = releaseAPIURL
        self.fetchData =
            fetchData
            ?? { request in
                let config = URLSessionConfiguration.ephemeral
                config.timeoutIntervalForRequest = 15
                config.timeoutIntervalForResource = 30
                let session = URLSession(configuration: config)
                defer { session.finishTasksAndInvalidate() }
                do {
                    return try await session.data(for: request)
                } catch let error as URLError where error.code == .cancelled {
                    throw CancellationError()
                }
            }
    }

    public func resolveLatestTemplate(minimumVersion: String) async throws -> UpstreamArtifact {
        try Task.checkCancellation()

        var request = URLRequest(url: releaseAPIURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("PetitMac", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await fetchData(request)
        if let httpResponse = response as? HTTPURLResponse,
            !(200...299).contains(httpResponse.statusCode)
        {
            throw TemplateResolutionError.invalidHTTPResponse(statusCode: httpResponse.statusCode)
        }

        return try Self.parseLatestTemplate(from: data, minimumVersion: minimumVersion)
    }

    public static func parseLatestTemplate(
        from data: Data,
        minimumVersion: String
    ) throws -> UpstreamArtifact {
        let release = try JSONDecoder().decode(GitHubReleaseResponse.self, from: data)
        let candidates = release.assets.compactMap { asset -> UpstreamArtifact? in
            guard let version = extractTemplateVersion(from: asset.name) else {
                return nil
            }
            guard !WineVersionParser.isVersion(version, olderThan: minimumVersion) else {
                return nil
            }
            guard asset.size > 0 else {
                return nil
            }
            guard
                let url = URL(string: asset.browserDownloadURL),
                isTrustedTemplateURL(url, expectedFileName: asset.name)
            else {
                return nil
            }
            guard let sha256 = parseSHA256Digest(asset.digest) else {
                return nil
            }
            return UpstreamArtifact(
                name: asset.name,
                version: version,
                url: url,
                expectedByteCount: asset.size,
                sha256: sha256
            )
        }

        guard
            let latest = candidates.max(by: { lhs, rhs in
                WineVersionParser.isVersion(lhs.version, olderThan: rhs.version)
            })
        else {
            throw TemplateResolutionError.noVerifiedTemplateAsset
        }
        return latest
    }

    private static func extractTemplateVersion(from assetName: String) -> String? {
        guard
            let match = assetName.wholeMatch(
                of: /^Template-([0-9]+(?:\.[0-9]+)*(?:_[0-9]+)?)\.tar\.xz$/
            )
        else {
            return nil
        }
        return String(match.1)
    }

    private static func isTrustedTemplateURL(_ url: URL, expectedFileName: String) -> Bool {
        url.scheme?.lowercased() == "https"
            && url.host?.lowercased() == "github.com"
            && url.standardized.path.hasPrefix("/Sikarugir-App/Template/releases/download/")
            && url.lastPathComponent == expectedFileName
    }

    private static func parseSHA256Digest(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("sha256:") else { return nil }
        let hex = String(trimmed.dropFirst("sha256:".count)).lowercased()
        guard hex.count == 64, hex.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            return nil
        }
        return hex
    }
}

private struct GitHubReleaseResponse: Decodable {
    let assets: [Asset]

    struct Asset: Decodable {
        let name: String
        let size: Int64
        let digest: String?
        let browserDownloadURL: String

        enum CodingKeys: String, CodingKey {
            case name
            case size
            case digest
            case browserDownloadURL = "browser_download_url"
        }
    }
}

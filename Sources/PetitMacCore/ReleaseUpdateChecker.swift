import Foundation

public struct EngineUpdateCheckResult: Sendable, Equatable {
    public let latestArtifact: UpstreamArtifact
    public let isUpdateAvailable: Bool

    public init(latestArtifact: UpstreamArtifact, isUpdateAvailable: Bool) {
        self.latestArtifact = latestArtifact
        self.isUpdateAvailable = isUpdateAvailable
    }
}

public enum UpdateCheckerError: LocalizedError {
    case invalidResponse
    case noCompatibleEngineFound

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "Impossible de lire les releases GitHub de Sikarugir."
        case .noCompatibleEngineFound:
            "Aucun moteur Wine Sikarugir compatible avec empreinte SHA-256 n'a été trouvé."
        }
    }
}

public struct ReleaseUpdateChecker: Sendable {
    public static let enginesLatestReleaseURL = URL(
        string: "https://api.github.com/repos/Sikarugir-App/Engines/releases/latest"
    )!

    public init() {}

    public func checkForEngineUpdate(
        installedWineVersion: String?,
        fallbackArtifact: UpstreamArtifact = LauncherConfiguration.pinnedEngine
    ) async throws -> EngineUpdateCheckResult {
        var request = URLRequest(url: Self.enginesLatestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("PetitMac/0.1", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw UpdateCheckerError.invalidResponse
        }

        let latest = try Self.parseLatestEngineAsset(from: data)
        let isNewer = Self.isRemoteVersionNewer(
            remoteVersion: latest.version,
            installedWineVersion: installedWineVersion,
            fallbackVersion: fallbackArtifact.version
        )
        return EngineUpdateCheckResult(latestArtifact: latest, isUpdateAvailable: isNewer)
    }

    public static func parseLatestEngineAsset(from jsonData: Data) throws -> UpstreamArtifact {
        let release = try JSONDecoder().decode(GitHubReleasePayload.self, from: jsonData)
        let prefix = "WS12WineSikarugir"
        let suffix = ".tar.xz"

        let candidates: [(artifact: UpstreamArtifact, versionComponents: [Int])] = release.assets
            .compactMap { asset in
                guard asset.name.hasPrefix(prefix), asset.name.hasSuffix(suffix) else { return nil }
                guard let digest = asset.digest, digest.lowercased().hasPrefix("sha256:") else {
                    return nil
                }
                guard let url = URL(string: asset.browserDownloadURL) else { return nil }

                let rawVersion = String(
                    asset.name.dropFirst(prefix.count).dropLast(suffix.count)
                )
                let components = parseVersionComponents(rawVersion)
                guard !components.isEmpty else { return nil }

                let sha256 = String(digest.dropFirst("sha256:".count)).lowercased()
                let artifact = UpstreamArtifact(
                    name: asset.name,
                    version: rawVersion,
                    url: url,
                    expectedByteCount: asset.size,
                    sha256: sha256
                )
                return (artifact, components)
            }

        guard
            let best = candidates.max(by: {
                compareVersions($0.versionComponents, $1.versionComponents) < 0
            })
        else {
            throw UpdateCheckerError.noCompatibleEngineFound
        }

        return best.artifact
    }

    public static func isRemoteVersionNewer(
        remoteVersion: String,
        installedWineVersion: String?,
        fallbackVersion: String
    ) -> Bool {
        let remoteComponents = parseVersionComponents(remoteVersion)
        guard !remoteComponents.isEmpty else { return false }

        let currentComponents: [Int]
        if let installedWineVersion {
            currentComponents = parseInstalledWineVersion(installedWineVersion)
        } else {
            currentComponents = parseVersionComponents(fallbackVersion)
        }

        guard !currentComponents.isEmpty else { return true }
        return compareVersions(currentComponents, remoteComponents) < 0
    }

    public static func parseInstalledWineVersion(_ raw: String) -> [Int] {
        // Examples: "wine sikarugir 11.0 (revision 1)" or "wine sikarugir 11.0"
        let numbers = raw.matches(of: /\d+/).compactMap { Int($0.output) }
        return numbers
    }

    public static func parseVersionComponents(_ raw: String) -> [Int] {
        // Examples: "11.0_1" -> [11, 0, 1], "11.0" -> [11, 0]
        raw.matches(of: /\d+/).compactMap { Int($0.output) }
    }

    private static func compareVersions(_ lhs: [Int], _ rhs: [Int]) -> Int {
        let maxCount = max(lhs.count, rhs.count)
        for index in 0..<maxCount {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right {
                return left < right ? -1 : 1
            }
        }
        return 0
    }
}

private struct GitHubReleasePayload: Decodable {
    let assets: [GitHubAssetPayload]
}

private struct GitHubAssetPayload: Decodable {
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

import CryptoKit
import Foundation

public struct SophonClient: Sendable {
    public static let buildEndpoint = URL(
        string: "https://sg-public-api.hoyoverse.com/downloader/sophon_chunk/api/getBuild"
    )!
    public static let platformAppID = "ddxf6vlr1reo"

    private static let maxManifestBytes = 256 * 1024 * 1024
    private static let maxChunkBytes = 256 * 1024 * 1024

    private static let allowedCDNDomains = [
        "hoyoverse.com",
        "hygxbgd.com",
        "yuanshen.com",
        "starrails.com",
        "zenlesszonezero.com",
    ]

    private let fetcher: any HTTPDataFetching

    public init(fetcher: any HTTPDataFetching = URLSessionHTTPFetcher(timeoutInterval: 60)) {
        self.fetcher = fetcher
    }

    public func fetchBuild(branch: HoYoPlayBranchInfo) async throws -> SophonBuild {
        var components = URLComponents(url: Self.buildEndpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "branch", value: branch.branch),
            URLQueryItem(name: "package_id", value: branch.packageID),
            URLQueryItem(name: "password", value: branch.password),
            URLQueryItem(name: "plat_app", value: Self.platformAppID),
        ]
        guard let url = components.url else {
            throw SophonError.invalidBuildResponse("Invalid getBuild URL.")
        }

        let (data, status) = try await fetcher.data(from: url)
        guard status == 200 else {
            throw DownloadError.invalidHTTPResponse(statusCode: status)
        }
        return try Self.parseBuildResponse(data)
    }

    public func fetchManifest(descriptor: SophonManifestDescriptor) async throws -> SophonManifest {
        guard let url = descriptor.manifestDownloadURL, Self.isAllowedCDNURL(url) else {
            throw SophonError.unsafeURL(descriptor.manifestURLPrefix)
        }

        let (rawData, status) = try await fetcher.data(from: url)
        guard status == 200 else {
            throw DownloadError.invalidHTTPResponse(statusCode: status)
        }

        let protobufData: Data
        if descriptor.isManifestCompressed {
            let maxBytes = Self.boundedOutputLimit(
                declared: descriptor.manifestUncompressedSize,
                slack: 1_048_576,
                minimum: 32 * 1024 * 1024,
                maximum: Self.maxManifestBytes
            )
            protobufData = try ZstdDecoder.decompress(rawData, maxOutputBytes: maxBytes)
        } else {
            protobufData = rawData
        }

        if !descriptor.manifestMD5.isEmpty {
            let actualMD5 = Self.md5Hex(of: protobufData)
            guard actualMD5 == descriptor.manifestMD5.lowercased() else {
                throw SophonError.checksumMismatch(file: descriptor.manifestID)
            }
        }

        return try SophonManifest.decode(protobuf: protobufData)
    }

    public func fetchChunkData(
        descriptor: SophonManifestDescriptor,
        chunk: SophonChunkRef
    ) async throws -> Data {
        guard let url = descriptor.chunkDownloadURL(for: chunk.id), Self.isAllowedCDNURL(url)
        else {
            throw SophonError.unsafeURL(descriptor.chunkURLPrefix)
        }

        let (rawData, status) = try await fetcher.data(from: url)
        guard status == 200 else {
            throw DownloadError.invalidHTTPResponse(statusCode: status)
        }

        if let expectedCompressedMD5 = chunk.compressedMD5, !expectedCompressedMD5.isEmpty {
            let actualCompressedMD5 = Self.md5Hex(of: rawData)
            guard actualCompressedMD5 == expectedCompressedMD5.lowercased() else {
                throw SophonError.checksumMismatch(file: chunk.id)
            }
        }

        let decoded: Data
        if descriptor.isChunkCompressed {
            let maxBytes = Self.boundedOutputLimit(
                declared: chunk.decodedSize,
                slack: 65_536,
                minimum: 16 * 1024 * 1024,
                maximum: Self.maxChunkBytes
            )
            decoded = try ZstdDecoder.decompress(rawData, maxOutputBytes: maxBytes)
        } else {
            decoded = rawData
        }

        let decodedMD5 = Self.md5Hex(of: decoded)
        guard decodedMD5 == chunk.decodedMD5.lowercased() else {
            throw SophonError.checksumMismatch(file: chunk.id)
        }

        return decoded
    }

    internal static func boundedOutputLimit(
        declared: Int64,
        slack: Int,
        minimum: Int,
        maximum: Int
    ) -> Int {
        let clampedDeclared = min(max(declared, 0), Int64(maximum))
        let withSlack = Int(clampedDeclared).addingReportingOverflow(slack)
        let candidate = withSlack.overflow ? maximum : withSlack.partialValue
        return min(max(candidate, minimum), maximum)
    }

    public static func isAllowedCDNURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
            let host = url.host?.lowercased(),
            !host.isEmpty
        else {
            return false
        }
        return allowedCDNDomains.contains { domain in
            host == domain || host.hasSuffix("." + domain)
        }
    }

    public static func md5Hex(of data: Data) -> String {
        HexEncoder.encode(Insecure.MD5.hash(data: data))
    }

    public static func md5Hex(ofFileAt fileURL: URL) throws -> String {
        try md5Hex(ofFileAt: fileURL, checkCancellation: false)
    }

    internal static func md5HexCancellable(ofFileAt fileURL: URL) throws -> String {
        try md5Hex(ofFileAt: fileURL, checkCancellation: true)
    }

    private static func md5Hex(ofFileAt fileURL: URL, checkCancellation: Bool) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = Insecure.MD5()
        while true {
            if checkCancellation {
                try Task.checkCancellation()
            }
            let chunk = try handle.read(upToCount: 1_048_576)
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        return HexEncoder.encode(hasher.finalize())
    }

    public static func parseBuildResponse(_ data: Data) throws -> SophonBuild {
        let envelope = try JSONDecoder().decode(BuildEnvelope.self, from: data)
        guard envelope.retcode == 0, let payload = envelope.data else {
            throw SophonError.invalidBuildResponse(
                envelope.message ?? "retcode \(envelope.retcode)")
        }

        let descriptors: [SophonManifestDescriptor] = payload.manifests.map { item in
            SophonManifestDescriptor(
                categoryID: item.category_id,
                matchingField: item.matching_field,
                manifestID: item.manifest.id,
                manifestMD5: item.manifest.checksum.lowercased(),
                manifestCompressedSize: Int64(item.manifest.compressed_size) ?? 0,
                manifestUncompressedSize: Int64(item.manifest.uncompressed_size) ?? 0,
                manifestURLPrefix: item.manifest_download.url_prefix,
                chunkURLPrefix: item.chunk_download.url_prefix,
                isManifestCompressed: item.manifest_download.compression == 1,
                isChunkCompressed: item.chunk_download.compression == 1,
                compressedTotalBytes: Int64(item.stats.compressed_size) ?? 0,
                uncompressedTotalBytes: Int64(item.stats.uncompressed_size) ?? 0,
                fileCount: Int(item.stats.file_count) ?? 0,
                chunkCount: Int(item.stats.chunk_count) ?? 0
            )
        }

        return SophonBuild(buildID: payload.build_id, tag: payload.tag, manifests: descriptors)
    }
}

private struct BuildEnvelope: Decodable {
    let retcode: Int
    let message: String?
    let data: BuildPayload?
}

private struct BuildPayload: Decodable {
    struct ManifestItem: Decodable {
        struct ManifestMeta: Decodable {
            let id: String
            let checksum: String
            let compressed_size: String
            let uncompressed_size: String
        }
        struct DownloadInfo: Decodable {
            let compression: Int
            let url_prefix: String
        }
        struct Stats: Decodable {
            let compressed_size: String
            let uncompressed_size: String
            let file_count: String
            let chunk_count: String
        }
        let category_id: String
        let matching_field: String
        let manifest: ManifestMeta
        let manifest_download: DownloadInfo
        let chunk_download: DownloadInfo
        let stats: Stats
    }

    let build_id: String
    let tag: String
    let manifests: [ManifestItem]
}

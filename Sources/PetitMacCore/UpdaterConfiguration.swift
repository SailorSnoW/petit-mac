import Foundation

/// Validated Sparkle 2 feed and signing configuration read from an app bundle's `Info.plist`.
public struct SparkleBundleConfiguration: Equatable, Sendable {
    public let feedURL: URL
    public let publicEDKey: String

    public init(feedURL: URL, publicEDKey: String) {
        self.feedURL = feedURL
        self.publicEDKey = publicEDKey
    }

    /// Resolves Sparkle configuration from the running bundle, returning `nil` for non-bundled
    /// development runs (e.g. `swift run`) or incomplete Info.plist metadata.
    public static func resolve(
        bundleURL: URL = Bundle.main.bundleURL,
        infoDictionary: [String: Any]? = Bundle.main.infoDictionary
    ) -> SparkleBundleConfiguration? {
        guard bundleURL.pathExtension.lowercased() == "app" else {
            return nil
        }
        guard
            let rawFeedURL = (infoDictionary?["SUFeedURL"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            !rawFeedURL.isEmpty,
            let feedURL = URL(string: rawFeedURL),
            feedURL.scheme?.lowercased() == "https",
            feedURL.host?.isEmpty == false
        else {
            return nil
        }
        guard
            let publicEDKey = (infoDictionary?["SUPublicEDKey"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            !publicEDKey.isEmpty,
            Data(base64Encoded: publicEDKey)?.count == 32
        else {
            return nil
        }
        return SparkleBundleConfiguration(feedURL: feedURL, publicEDKey: publicEDKey)
    }
}

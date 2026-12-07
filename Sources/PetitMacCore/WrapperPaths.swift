import Foundation

public struct WrapperPaths: Sendable, Equatable {
    public let wrapperURL: URL

    public init(wrapperURL: URL) {
        self.wrapperURL = wrapperURL
    }

    public var contentsURL: URL {
        wrapperURL.appendingPathComponent("Contents", isDirectory: true)
    }

    public var infoPlistURL: URL {
        contentsURL.appendingPathComponent("Info.plist")
    }

    public var sikarugirExecutableURL: URL {
        contentsURL
            .appendingPathComponent("MacOS", isDirectory: true)
            .appendingPathComponent("Sikarugir")
    }

    public var sharedSupportURL: URL {
        contentsURL.appendingPathComponent("SharedSupport", isDirectory: true)
    }

    public var wineURL: URL {
        sharedSupportURL.appendingPathComponent("wine", isDirectory: true)
    }

    public var wineVersionURL: URL {
        wineURL.appendingPathComponent("version")
    }

    public var winetricksURL: URL {
        sharedSupportURL.appendingPathComponent("winetricks")
    }

    public var prefixURL: URL {
        sharedSupportURL.appendingPathComponent("prefix", isDirectory: true)
    }

    public var systemRegistryURL: URL {
        prefixURL.appendingPathComponent("system.reg")
    }

    public var userRegistryURL: URL {
        prefixURL.appendingPathComponent("user.reg")
    }

    public var driveCURL: URL {
        prefixURL.appendingPathComponent("drive_c", isDirectory: true)
    }

    public var vcRuntimeDLLURL: URL {
        driveCURL
            .appendingPathComponent("windows", isDirectory: true)
            .appendingPathComponent("system32", isDirectory: true)
            .appendingPathComponent("vcruntime140.dll")
    }

    public func driveCFileURL(relativeProgramPath: String) -> URL {
        let trimmed = relativeProgramPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return trimmed.split(separator: "/").reduce(driveCURL) { partial, component in
            partial.appendingPathComponent(String(component))
        }
    }
}

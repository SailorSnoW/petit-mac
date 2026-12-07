import Foundation

public struct GameStateStore: Sendable {
    private let baseDirectory: URL

    public init(baseDirectory: URL = LauncherConfiguration.applicationSupportURL()) {
        self.baseDirectory = baseDirectory
    }

    public var recordFileURL: URL {
        baseDirectory.appendingPathComponent("game-install.json")
    }

    public var preferencesFileURL: URL {
        baseDirectory.appendingPathComponent("preferences.json")
    }

    public func loadRecord() -> GameInstallRecord {
        if let data = try? Data(contentsOf: recordFileURL),
            let decoded = try? JSONDecoder().decode(GameInstallRecord.self, from: data)
        {
            return decoded
        }
        return GameInstallRecord(
            installDirectoryPath: LauncherConfiguration.defaultGameInstallURL().path
        )
    }

    public func saveRecord(_ record: GameInstallRecord) throws {
        try FileManager.default.createDirectory(
            at: baseDirectory,
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(record)
        try data.write(to: recordFileURL, options: .atomic)
    }

    public func loadPreferences() -> LauncherPreferences {
        if let data = try? Data(contentsOf: preferencesFileURL),
            let decoded = try? JSONDecoder().decode(LauncherPreferences.self, from: data)
        {
            return decoded
        }
        return LauncherPreferences()
    }

    public func savePreferences(_ preferences: LauncherPreferences) throws {
        try FileManager.default.createDirectory(
            at: baseDirectory,
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(preferences)
        try data.write(to: preferencesFileURL, options: .atomic)
    }
}

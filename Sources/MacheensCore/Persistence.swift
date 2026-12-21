import Foundation

public struct PersistedAppState: Codable, Sendable, Equatable {
    public var machines: [MachineConfig]
    public var preferences: AppPreferences

    public init(machines: [MachineConfig] = [], preferences: AppPreferences = AppPreferences()) {
        self.machines = machines
        self.preferences = preferences
    }
}

public protocol StatePersistence: Sendable {
    func load() -> PersistedAppState
    func save(_ state: PersistedAppState)
}

public final class JSONStatePersistence: StatePersistence, @unchecked Sendable {
    private let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            self.fileURL = appSupport
                .appendingPathComponent("macheens", isDirectory: true)
                .appendingPathComponent("config.json")
        }
    }

    public func load() -> PersistedAppState {
        guard let data = try? Data(contentsOf: fileURL) else {
            return PersistedAppState()
        }
        let decoder = JSONDecoder()
        return (try? decoder.decode(PersistedAppState.self, from: data)) ?? PersistedAppState()
    }

    public func save(_ state: PersistedAppState) {
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(state) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

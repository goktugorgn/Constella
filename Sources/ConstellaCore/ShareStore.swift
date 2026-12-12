import Foundation

public struct ShareSettings: Codable, Equatable, Sendable {
    public var shares: [Share] = []
    public var paused: Set<UUID> = []

    public init() {}

    public func shares(for fileProtocol: ShareProtocol) -> [Share] {
        shares.filter { $0.connectionProtocol == fileProtocol }
    }
}

@MainActor
public protocol ShareStore {
    func load() throws -> ShareSettings
    func save(_ settings: ShareSettings) throws
}

public struct JSONShareStore: ShareStore {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static var applicationSupport: Self {
        let root = URL.applicationSupportDirectory
        return Self(url: root.appending(path: "Constella/Shares.json"))
    }

    public func load() throws -> ShareSettings {
        do {
            return try JSONDecoder().decode(ShareSettings.self, from: Data(contentsOf: url))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return ShareSettings()
        }
    }

    public func save(_ settings: ShareSettings) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(settings).write(to: url, options: .atomic)
    }
}

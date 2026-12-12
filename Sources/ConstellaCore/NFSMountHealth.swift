import Foundation

public struct NetworkMountInfo: Equatable, Sendable {
    public let isUnresponsive: Bool
    public let version: String?
    public let transport: String?

    public init(isUnresponsive: Bool, version: String? = nil, transport: String? = nil) {
        self.isUnresponsive = isUnresponsive
        self.version = version
        self.transport = transport
    }
}

enum NFSMountHealth {
    private struct Entry: Decodable {
        let path: String
        let status: Status?
        let parameters: Parameters?

        enum CodingKeys: String, CodingKey {
            case path = "Mount Point"
            case status = "Status flags"
            case parameters = "Current mount parameters"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            path = try container.decode(String.self, forKey: .path)
            status = try container.decodeIfPresent(Status.self, forKey: .status)
            parameters = try? container.decode(Parameters.self, forKey: .parameters)
        }
    }

    private struct Parameters: Decodable {
        let options: [String]

        enum CodingKeys: String, CodingKey {
            case options = "NFS parameters"
        }

        var version: String? {
            guard let option = options.first(where: { $0.hasPrefix("vers=") }) else { return nil }
            let value = option.dropFirst("vers=".count)
            return value.wholeMatch(of: /[0-9]+(\.[0-9]+)?/) == nil ? nil : String(value)
        }

        var transport: String? {
            options.first { ["tcp", "udp", "tcp6", "udp6"].contains($0) }?.uppercased()
        }
    }

    private struct Status: Decodable {
        let flags: [String]?

        enum CodingKeys: String, CodingKey {
            case flags = "Flags"
        }
    }

    static func read(at mountPath: String? = nil) -> [MountedShare: NetworkMountInfo]? {
        // A dedicated test path distinguishes two mounts of the same export.
        // Normal health checks list all mounts without resolving their paths.
        let arguments = ["-f", "JSON", "-m"] + (mountPath.map { [$0] } ?? [])
        guard let data = MountReportCommand.read("/usr/bin/nfsstat", arguments: arguments) else { return nil }
        return decode(data)
    }

    static func decode(_ data: Data) -> [MountedShare: NetworkMountInfo]? {
        guard let report = try? JSONDecoder().decode([String: Entry].self, from: data) else { return nil }
        return Dictionary(uniqueKeysWithValues: report.map { source, entry in
            let flags = entry.status?.flags ?? []
            let volume = MountedShare(path: entry.path, source: source)
            let unresponsive = flags.contains("not responding") || flags.contains("dead")
            return (volume, NetworkMountInfo(isUnresponsive: unresponsive, version: entry.parameters?.version,
                                         transport: entry.parameters?.transport))
        })
    }
}

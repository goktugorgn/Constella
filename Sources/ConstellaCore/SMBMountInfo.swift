import Foundation

enum SMBMountInfo {
    private struct Entry: Decodable {
        let version: String?

        enum CodingKeys: String, CodingKey {
            case version = "SMB_VERSION"
        }
    }

    static func read(at mountPath: String) -> NetworkMountInfo? {
        guard let data = MountReportCommand.read("/usr/bin/smbutil",
                                                 arguments: ["statshares", "-m", mountPath, "-f", "Json"]) else {
            return nil
        }
        return decode(data)
    }

    static func decode(_ data: Data) -> NetworkMountInfo? {
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data), entries.count == 1,
              let raw = entries.first?.version, raw.hasPrefix("SMB_") else { return nil }
        let dialect = raw.dropFirst(4)
        guard dialect.wholeMatch(of: /[0-9]+(\.[0-9]+){0,2}/) != nil else { return nil }
        return NetworkMountInfo(isUnresponsive: false, version: dialect == "2.002" ? "2.0.2" : String(dialect))
    }
}

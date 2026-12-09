import Dispatch
import Foundation

public struct NFSMountInfo: Equatable, Sendable {
    public let isUnresponsive: Bool
    public let version: String?

    public init(isUnresponsive: Bool, version: String? = nil) {
        self.isUnresponsive = isUnresponsive
        self.version = version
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
    }

    private struct Status: Decodable {
        let flags: [String]?

        enum CodingKeys: String, CodingKey {
            case flags = "Flags"
        }
    }

    static func read() -> [MountedShare: NFSMountInfo]? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/nfsstat")
        // Listing all mounts avoids resolving or reading paths on the remote volume.
        process.arguments = ["-m", "-f", "JSON"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let deadline = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3, execute: deadline)
        let data = try? output.fileHandleForReading.readToEnd()
        process.waitUntilExit()
        deadline.cancel()
        guard process.terminationStatus == 0, let data else { return nil }
        return decode(data)
    }

    static func decode(_ data: Data) -> [MountedShare: NFSMountInfo]? {
        guard let report = try? JSONDecoder().decode([String: Entry].self, from: data) else { return nil }
        return Dictionary(uniqueKeysWithValues: report.map { source, entry in
            let flags = entry.status?.flags ?? []
            let volume = MountedShare(path: entry.path, source: source)
            let unresponsive = flags.contains("not responding") || flags.contains("dead")
            return (volume, NFSMountInfo(isUnresponsive: unresponsive, version: entry.parameters?.version))
        })
    }
}

import Dispatch
import Foundation

enum NFSMountHealth {
    private struct Entry: Decodable {
        let path: String
        let status: Status?

        enum CodingKeys: String, CodingKey {
            case path = "Mount Point"
            case status = "Status flags"
        }
    }

    private struct Status: Decodable {
        let flags: [String]?

        enum CodingKeys: String, CodingKey {
            case flags = "Flags"
        }
    }

    static func read() -> Set<MountedShare>? {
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

    static func decode(_ data: Data) -> Set<MountedShare>? {
        guard let report = try? JSONDecoder().decode([String: Entry].self, from: data) else { return nil }
        return Set(report.compactMap { source, entry in
            let flags = entry.status?.flags ?? []
            guard flags.contains("not responding") || flags.contains("dead") else { return nil }
            return MountedShare(path: entry.path, source: source)
        })
    }
}

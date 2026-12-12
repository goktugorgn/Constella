import Dispatch
import Foundation

enum MountReportCommand {
    static func read(_ executable: String, arguments: [String]) -> Data? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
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
        return data
    }
}

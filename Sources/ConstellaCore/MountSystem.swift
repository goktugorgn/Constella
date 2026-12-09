import ConstellaSystem
import Darwin
import Dispatch
import Foundation
import Network

public struct MountedShare: Hashable, Sendable {
    public let path: String
    public let source: String

    public init(path: String, source: String) {
        self.path = path
        self.source = source
    }

    var endpoint: Endpoint? { Endpoint(mountedFrom: source) }
}

public enum MountError: LocalizedError, Sendable {
    case system(Int32)
    case noVolume
    case volumeChanged

    public var errorDescription: String? {
        switch self {
        case .system(EACCES), .system(EPERM):
            "Access denied. Check the export path and the server’s NFS permissions for this Mac."
        case .system(ENOENT):
            "The server or export path could not be found."
        case .system(EBUSY):
            "The volume is in use. Close Finder windows and files on this share, then try again."
        case .system(ETIMEDOUT):
            "The connection attempt timed out."
        case .system(EINPROGRESS):
            "macOS did not confirm cancellation. Check Finder before restarting Constella to retry."
        case .system(let code):
            if code > 0 {
                "macOS reported \(String(cString: strerror(code))) (\(code))."
            } else {
                "macOS could not complete the NFS operation (\(code)). Check the address and export permissions."
            }
        case .noVolume:
            "macOS did not report a mounted NFS volume."
        case .volumeChanged:
            "The mounted volume changed before it could be disconnected."
        }
    }

    var mayTryBackup: Bool {
        switch self {
        case .system(ETIMEDOUT), .system(ENETDOWN), .system(ENETUNREACH),
             .system(EHOSTDOWN), .system(EHOSTUNREACH), .system(ECONNREFUSED),
             .system(ECONNRESET), .system(-6602):
            true
        default:
            false
        }
    }

    var needsReachabilityCheck: Bool {
        if case .system(-6602) = self { return true }
        return false
    }

    var isStillRunning: Bool {
        if case .system(EINPROGRESS) = self { return true }
        return false
    }
}

@MainActor
public protocol MountSystem {
    func mountedShares() throws -> [MountedShare]
    func mountInfo() async -> [MountedShare: NFSMountInfo]?
    func mount(_ endpoint: Endpoint, version: NFSVersion, readOnly: Bool, interactive: Bool,
               localLocks: Bool) async throws -> [String]
    func unmount(_ volume: MountedShare, force: Bool) async throws
    func isReachable(_ endpoint: Endpoint) async -> Bool
}

public struct MacMountSystem: MountSystem {
    public init() {}

    public func mountedShares() throws -> [MountedShare] {
        try Self.snapshot()
    }

    public func mountInfo() async -> [MountedShare: NFSMountInfo]? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: NFSMountHealth.read())
            }
        }
    }

    public func mount(_ endpoint: Endpoint, version: NFSVersion, readOnly: Bool,
                      interactive: Bool, localLocks: Bool = false) async throws -> [String] {
        let url = try endpoint.url(version: version, localLocks: localLocks)
        return try await withCheckedThrowingContinuation { continuation in
            // NetFS completes on its own Dispatch queue, outside the main actor.
            let completion: @Sendable (Int32, CFArray?) -> Void = { status, paths in
                let mountPaths = (paths as? [String]) ?? []
                if status == 0 || status == EEXIST {
                    continuation.resume(returning: mountPaths)
                } else {
                    continuation.resume(throwing: MountError.system(status))
                }
            }
            ConstellaMountNFS(url as CFURL, readOnly, interactive, completion)
        }
    }

    public func unmount(_ volume: MountedShare, force: Bool = false) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    guard try Self.snapshot().contains(volume) else { throw MountError.volumeChanged }
                    guard Darwin.unmount(volume.path, force ? MNT_FORCE : 0) == 0 else {
                        throw MountError.system(errno)
                    }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    public func isReachable(_ endpoint: Endpoint) async -> Bool {
        await withCheckedContinuation { continuation in
            TCPProbe(host: endpoint.host, continuation: continuation).start()
        }
    }

    private nonisolated static func snapshot() throws -> [MountedShare] {
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count >= 0 else { throw MountError.system(errno) }
        let empty: statfs = .init()
        var mounts = Array(repeating: empty, count: Int(count) + 8)
        let total = mounts.withUnsafeMutableBufferPointer {
            getfsstat($0.baseAddress, Int32($0.count * MemoryLayout<statfs>.stride), MNT_NOWAIT)
        }
        guard total >= 0 else { throw MountError.system(errno) }
        // The kernel table can change between the count and read calls.
        guard total < mounts.count else { throw MountError.system(EAGAIN) }
        return mounts.prefix(Int(total)).compactMap { entry in
            guard string(entry.f_fstypename) == "nfs" else { return nil }
            return MountedShare(path: string(entry.f_mntonname), source: string(entry.f_mntfromname))
        }
    }

    private nonisolated static func string<T>(_ value: T) -> String {
        withUnsafeBytes(of: value) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

// The connection handler, deadline, and continuation are confined to one queue.
private final class TCPProbe: @unchecked Sendable {
    private let queue = DispatchQueue(label: "Constella.Reachability")
    private let connection: NWConnection
    private var continuation: CheckedContinuation<Bool, Never>?

    init(host: String, continuation: CheckedContinuation<Bool, Never>) {
        connection = NWConnection(host: NWEndpoint.Host(host), port: 2049, using: .tcp)
        self.continuation = continuation
    }

    func start() {
        connection.stateUpdateHandler = { [self] state in
            switch state {
            case .ready: finish(true)
            case .failed, .cancelled: finish(false)
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 3) { [weak self] in self?.finish(false) }
    }

    private func finish(_ reachable: Bool) {
        guard let continuation else { return }
        self.continuation = nil
        connection.stateUpdateHandler = nil
        connection.cancel()
        continuation.resume(returning: reachable)
    }
}

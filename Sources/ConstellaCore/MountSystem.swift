import ConstellaSystem
import Darwin
import Dispatch
import Foundation
import Network

public struct MountedShare: Hashable, Sendable {
    public let path: String
    public let source: String
    public let fileProtocol: ShareProtocol
    public let isReadOnly: Bool

    public init(path: String, source: String, fileProtocol: ShareProtocol = .nfs, isReadOnly: Bool = false) {
        self.path = path
        self.source = source
        self.fileProtocol = fileProtocol
        self.isReadOnly = isReadOnly
    }

    var endpoint: Endpoint? { Endpoint(mountedFrom: source, fileProtocol: fileProtocol) }

    func accepts(_ share: Share) -> Bool {
        guard fileProtocol == share.connectionProtocol else { return false }
        guard fileProtocol == .smb else { return true }
        if share.readOnly && !isReadOnly { return false }
        guard let smbUser = share.smbUser else { return true }
        let account = Endpoint.smbMountURL(source)?.user
        if smbUser.contains(";") { return account?.lowercased() == smbUser.lowercased() }
        return account?.split(separator: ";").last?.lowercased() == smbUser.lowercased()
    }
}

public enum MountError: LocalizedError, Sendable {
    case system(Int32)
    case noVolume
    case volumeChanged
    case testNotReadOnly
    case testCleanup(path: String, reason: String)

    public var errorDescription: String? { description(for: .nfs) }

    func description(for fileProtocol: ShareProtocol) -> String {
        if fileProtocol == .smb {
            switch self {
            case .system(EACCES), .system(EPERM), .system(EAUTH):
                return "SMB access denied. Check the account and share permissions, then connect manually to sign in."
            case .system(ENOENT):
                return "The SMB server or share could not be found."
            case .system(ECANCELED), .system(-128):
                return "SMB sign-in was cancelled."
            case .system(let code) where code < 0:
                return "macOS could not connect to the SMB share (\(code)). Check its name and sign-in."
            case .noVolume:
                return "macOS did not report a mounted SMB volume."
            default:
                break
            }
        }
        return switch self {
        case .system(EACCES), .system(EPERM):
            "Access denied. Check the export path and the server’s NFS permissions for this Mac."
        case .system(ENOENT):
            "The server or export path could not be found."
        case .system(EBUSY):
            "The volume is in use. Close Finder windows and files on this share, then try again."
        case .system(ETIMEDOUT):
            "The connection attempt timed out."
        case .system(EPROGUNAVAIL):
            "The server did not provide the requested NFS service. Check that NFS is enabled and the selected protocol is supported."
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
        case .testNotReadOnly:
            "macOS did not mount the test share read-only."
        case .testCleanup(let path, let reason):
            "Could not clean up the temporary test mount at \(path). \(reason)"
        }
    }

    var mayTryBackup: Bool {
        if needsReachabilityCheck { return true }
        return switch self {
        case .system(ETIMEDOUT), .system(ENETDOWN), .system(ENETUNREACH),
             .system(EHOSTDOWN), .system(EHOSTUNREACH), .system(ECONNREFUSED), .system(ECONNRESET):
            true
        default:
            false
        }
    }

    var needsReachabilityCheck: Bool {
        switch self {
        case .system(EPROGUNAVAIL), .system(-6602): true
        default: false
        }
    }

    var isStillRunning: Bool {
        if case .system(EINPROGRESS) = self { return true }
        return false
    }

    var isUserCancelled: Bool {
        switch self {
        case .system(ECANCELED), .system(-128): true
        default: false
        }
    }
}

@MainActor
public protocol MountSystem {
    func mountedShares() throws -> [MountedShare]
    func mountInfo(for volumes: [MountedShare]) async -> [MountedShare: NetworkMountInfo]?
    func mount(_ endpoint: Endpoint, version: NFSVersion, readOnly: Bool, interactive: Bool,
               localLocks: Bool, normalizeNames: Bool, smbUser: String?) async throws -> [String]
    func testMount(_ endpoint: Endpoint, version: NFSVersion, localLocks: Bool,
                   normalizeNames: Bool, smbUser: String?, forceSMBSignIn: Bool) async throws -> NetworkMountInfo?
    func unmount(_ volume: MountedShare, force: Bool) async throws
    func isReachable(_ endpoint: Endpoint) async -> Bool
}

public struct MacMountSystem: MountSystem {
    nonisolated static let testMountPrefix: String = {
        let directory = URL.temporaryDirectory.path
        // NetFS rejects explicit mount points with symbolic links in the path.
        guard let resolved = realpath(directory, nil) else { return directory + "/Constella-ConnectionTest-" }
        defer { free(resolved) }
        return String(cString: resolved) + "/Constella-ConnectionTest-"
    }()
    private nonisolated static let testCleanupQueue = DispatchQueue(label: "Constella.ConnectionTest.Cleanup")

    public init() {}

    public func mountedShares() throws -> [MountedShare] {
        try Self.snapshot().filter { !$0.path.hasPrefix(Self.testMountPrefix) }
    }

    public func mountInfo(for volumes: [MountedShare]) async -> [MountedShare: NetworkMountInfo]? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let nfsReport = volumes.contains { $0.fileProtocol == .nfs } ? NFSMountHealth.read() : nil
                var report = nfsReport ?? [:]
                for volume in volumes where volume.fileProtocol == .smb {
                    report[volume] = SMBMountInfo.read(at: volume.path)
                }
                continuation.resume(returning: nfsReport == nil && report.isEmpty ? nil : report)
            }
        }
    }

    public func mount(_ endpoint: Endpoint, version: NFSVersion, readOnly: Bool,
                      interactive: Bool, localLocks: Bool = false, normalizeNames: Bool = false,
                      smbUser: String? = nil) async throws -> [String] {
        let url = try endpoint.url(version: version, localLocks: localLocks, normalizeNames: normalizeNames,
                                   smbUser: smbUser)
        return try await requestMount(url, readOnly: readOnly, interactive: interactive)
    }

    public func testMount(_ endpoint: Endpoint, version: NFSVersion, localLocks: Bool,
                          normalizeNames: Bool = false, smbUser: String? = nil,
                          forceSMBSignIn: Bool = false) async throws -> NetworkMountInfo? {
        let url = try endpoint.url(version: version, localLocks: localLocks, normalizeNames: normalizeNames,
                                   smbUser: smbUser)
        let path = Self.testMountPrefix + UUID().uuidString
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        let result: Result<NetworkMountInfo?, Error>
        do {
            _ = try await requestMount(url, readOnly: true, interactive: endpoint.fileProtocol == .smb,
                                       forceSMBSignIn: forceSMBSignIn,
                                       mountPoint: URL(filePath: path, directoryHint: .isDirectory)) {
                // A request that outlives its timeout can still complete at this path.
                Self.testCleanupQueue.async { try? Self.cleanUpTestMount(at: path) }
            }
            guard let volume = try Self.snapshot().first(where: {
                $0.path == path && $0.fileProtocol == endpoint.fileProtocol
            }) else {
                throw MountError.noVolume
            }
            if volume.fileProtocol == .smb && !volume.isReadOnly {
                throw MountError.testNotReadOnly
            }
            let info = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    let info = switch volume.fileProtocol {
                    case .nfs: NFSMountHealth.read(at: path)?[volume]
                    case .smb: SMBMountInfo.read(at: path)
                    }
                    continuation.resume(returning: info)
                }
            }
            result = .success(info)
        } catch {
            result = .failure(error)
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Self.testCleanupQueue.async {
                continuation.resume(with: Result { try Self.cleanUpTestMount(at: path) })
            }
        }
        return try result.get()
    }

    private func requestMount(_ url: URL, readOnly: Bool, interactive: Bool, forceSMBSignIn: Bool = false,
                              mountPoint: URL? = nil,
                              lateCompletion: (@Sendable () -> Void)? = nil) async throws -> [String] {
        let allowAuthenticationUI = interactive && url.scheme == "smb"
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
            ConstellaMountShare(url as CFURL, mountPoint as CFURL?, readOnly, interactive, allowAuthenticationUI,
                                allowAuthenticationUI && forceSMBSignIn,
                                lateCompletion, completion)
        }
    }

    public func unmount(_ volume: MountedShare, force: Bool = false) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try Self.unmountVolume(volume, force: force) })
            }
        }
    }

    public func isReachable(_ endpoint: Endpoint) async -> Bool {
        await withCheckedContinuation { continuation in
            TCPProbe(host: endpoint.host, port: endpoint.fileProtocol.port, continuation: continuation).start()
        }
    }

    private nonisolated static func cleanUpTestMount(at path: String) throws {
        do {
            if let volume = try snapshot().first(where: { $0.path == path }) {
                try unmountVolume(volume, force: false)
            }
            // Remove only the empty mount point, even if a late mount raced cleanup.
            if rmdir(path) != 0, errno != ENOENT { throw MountError.system(errno) }
        } catch {
            throw MountError.testCleanup(path: path, reason: error.localizedDescription)
        }
    }

    private nonisolated static func unmountVolume(_ volume: MountedShare, force: Bool) throws {
        guard try snapshot().contains(volume) else { throw MountError.volumeChanged }
        guard Darwin.unmount(volume.path, force ? MNT_FORCE : 0) == 0 else {
            throw MountError.system(errno)
        }
    }

    nonisolated static func snapshot() throws -> [MountedShare] {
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
            let fileProtocol: ShareProtocol
            switch string(entry.f_fstypename) {
            case "nfs": fileProtocol = .nfs
            case "smbfs": fileProtocol = .smb
            default: return nil
            }
            return MountedShare(path: string(entry.f_mntonname), source: string(entry.f_mntfromname),
                                fileProtocol: fileProtocol,
                                isReadOnly: fileProtocol == .smb && entry.f_flags & UInt32(MNT_RDONLY) != 0)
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

    init(host: String, port: UInt16, continuation: CheckedContinuation<Bool, Never>) {
        connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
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

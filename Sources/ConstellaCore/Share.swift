import Darwin
import Foundation

public enum ShareProtocol: String, CaseIterable, Codable, Sendable {
    case nfs, smb

    public var title: String { rawValue.uppercased() }
    var port: UInt16 { self == .nfs ? 2049 : 445 }
}

public enum NFSVersion: String, CaseIterable, Codable, Sendable {
    case automatic, v41, v40, v3

    public var title: String {
        switch self {
        case .automatic: "Automatic"
        case .v41: "NFS 4.1"
        case .v40: "NFS 4.0"
        case .v3: "NFS 3"
        }
    }

    var mountOption: String {
        switch self {
        case .automatic: "4.1-3"
        case .v41: "4.1"
        case .v40: "4.0"
        case .v3: "3"
        }
    }
}

public struct Share: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var host: String
    public var backupHost: String
    public var exportPath: String
    public var version: NFSVersion
    public var readOnly: Bool
    public var autoConnect: Bool
    public var localLocks: Bool?
    public var normalizeNames: Bool?
    public var fileProtocol: ShareProtocol?
    public var smbUser: String?

    public init(id: UUID = UUID(), name: String = "", host: String = "", backupHost: String = "",
                exportPath: String = "", version: NFSVersion = .automatic, readOnly: Bool = false,
                autoConnect: Bool = false, localLocks: Bool? = nil, normalizeNames: Bool? = nil,
                fileProtocol: ShareProtocol? = nil, smbUser: String? = nil) {
        self.id = id
        self.name = name
        self.host = host
        self.backupHost = backupHost
        self.exportPath = exportPath
        self.version = version
        self.readOnly = readOnly
        self.autoConnect = autoConnect
        self.localLocks = localLocks
        self.normalizeNames = normalizeNames
        self.fileProtocol = fileProtocol
        self.smbUser = smbUser
    }

    public var connectionProtocol: ShareProtocol { fileProtocol ?? .nfs }
    public var usesLocalLocks: Bool { connectionProtocol == .nfs && version == .v3 && localLocks == true }
    public var usesNameNormalization: Bool { connectionProtocol == .nfs && normalizeNames == true }

    public var protocolLabel: String {
        switch connectionProtocol {
        case .nfs: version == .automatic ? "NFS Auto" : version.title
        case .smb: "SMB"
        }
    }

    var endpoints: [Endpoint] {
        [host, backupHost].filter { !$0.isEmpty }.map {
            Endpoint(host: $0, path: exportPath, fileProtocol: connectionProtocol)
        }
    }

    public func validated() throws -> Share {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw ShareError.missingName }
        var share = try validatedConnection()
        share.name = name
        return share
    }

    func validatedConnection() throws -> Share {
        var share = self
        share.host = try Endpoint.normalize(host: host)
        if backupHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            share.backupHost = ""
        } else {
            share.backupHost = try Endpoint.normalize(host: backupHost)
            guard share.backupHost != share.host else { throw ShareError.identicalHosts }
        }
        if share.connectionProtocol == .smb {
            share.exportPath = try Endpoint.normalizeSMBShare(exportPath)
            share.smbUser = try Self.normalizeSMBUser(smbUser)
            share.version = .automatic
        } else {
            share.exportPath = try Endpoint.normalize(path: exportPath)
            share.smbUser = nil
        }
        share.localLocks = share.usesLocalLocks ? true : nil
        share.normalizeNames = share.usesNameNormalization ? true : nil
        return share
    }

    static func normalizeSMBUser(_ input: String?) throws -> String? {
        let user = input?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard user.rangeOfCharacter(from: .controlCharacters) == nil, !user.contains(":") else {
            throw ShareError.invalidSMBUser
        }
        return user.isEmpty ? nil : user
    }

    func connectionMatches(_ other: Share) -> Bool {
        connectionProtocol == other.connectionProtocol && endpoints == other.endpoints &&
            readOnly == other.readOnly && version == other.version && smbUser == other.smbUser &&
            usesLocalLocks == other.usesLocalLocks && usesNameNormalization == other.usesNameNormalization
    }
}

public struct Endpoint: Hashable, Sendable {
    public let host: String
    public let path: String
    public let fileProtocol: ShareProtocol

    public init(host: String, path: String, fileProtocol: ShareProtocol = .nfs) {
        self.host = host
        self.path = path
        self.fileProtocol = fileProtocol
    }

    func matches(_ other: Endpoint) -> Bool {
        guard fileProtocol == other.fileProtocol, host == other.host else { return false }
        return fileProtocol == .smb ? path.lowercased() == other.path.lowercased() : path == other.path
    }

    static func normalize(host input: String) throws -> String {
        var host = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if host.hasPrefix("[") && host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
        }
        if host.contains(":") {
            var address = in6_addr()
            guard inet_pton(AF_INET6, host, &address) == 1 else { throw ShareError.invalidHost(input) }
            var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            inet_ntop(AF_INET6, &address, &buffer, socklen_t(buffer.count))
            return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        }

        if host.hasSuffix(".") { host.removeLast() }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        guard host.utf8.count <= 253, !labels.isEmpty, labels.allSatisfy({
            !$0.isEmpty && $0.count <= 63 && !$0.hasPrefix("-") && !$0.hasSuffix("-") &&
                $0.unicodeScalars.allSatisfy(allowed.contains)
        }) else { throw ShareError.invalidHost(input) }
        return host
    }

    static func normalize(path: String) throws -> String {
        let components = path.split(separator: "/")
        guard path.hasPrefix("/"), !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              !components.contains("."), !components.contains("..") else { throw ShareError.invalidPath }
        return "/" + components.joined(separator: "/")
    }

    static func normalizeSMBShare(_ input: String) throws -> String {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\\"),
              name.rangeOfCharacter(from: .controlCharacters) == nil else { throw ShareError.invalidSMBShare }
        return name
    }

    func url(version: NFSVersion, localLocks: Bool = false, normalizeNames: Bool = false,
             smbUser: String? = nil) throws -> URL {
        var components = URLComponents()
        components.scheme = fileProtocol.rawValue
        components.host = host.contains(":") ? "[\(host)]" : host
        if fileProtocol == .smb {
            components.path = path.isEmpty ? "" : "/" + path
            components.user = smbUser
        } else {
            components.path = path
            var options = "vers:\(version.mountOption)"
            if version == .v3 && localLocks { options += ",locallocks" }
            if normalizeNames { options += ",nfc" }
            components.percentEncodedQuery = "options=\(options)"
        }
        guard let url = components.url else { throw ShareError.invalidHost(host) }
        return url
    }

    init?(mountedFrom source: String, fileProtocol: ShareProtocol = .nfs) {
        if fileProtocol == .smb {
            guard let parts = Self.smbMountURL(source), let rawHost = parts.host,
                  let host = try? Self.normalize(host: rawHost), parts.path.hasPrefix("/"),
                  let share = try? Self.normalizeSMBShare(String(parts.path.dropFirst())) else { return nil }
            self.init(host: host, path: share, fileProtocol: .smb)
            return
        }
        let host: String
        let path: String
        if source.hasPrefix("nfs://"), let parts = URLComponents(string: source), let name = parts.host {
            host = name
            path = parts.path
        } else if let separator = source.range(of: ":/") {
            host = String(source[..<separator.lowerBound])
            path = String(source[source.index(after: separator.lowerBound)...])
        } else {
            return nil
        }
        guard let host = try? Self.normalize(host: host), let path = try? Self.normalize(path: path) else {
            return nil
        }
        self.init(host: host, path: path)
    }

    static func smbMountURL(_ source: String) -> URLComponents? {
        if source.hasPrefix("//") { return URLComponents(string: "smb:" + source) }
        guard source.hasPrefix("smb://") else { return nil }
        return URLComponents(string: source)
    }
}

enum ShareError: LocalizedError, Equatable {
    case missingName, invalidHost(String), identicalHosts, invalidPath, invalidSMBShare, invalidSMBUser
    case smbShareRequired
    case duplicate, connected, busy, unknownMountState

    var errorDescription: String? {
        switch self {
        case .missingName: "Enter a share name."
        case .invalidHost(let value): "Enter a hostname or IP address. Invalid server: \(value)"
        case .identicalHosts: "The backup address must differ from the primary address."
        case .invalidPath: "Enter an absolute NFS export path, such as /exports/files."
        case .invalidSMBShare: "Enter the SMB share name without a server address or folder path."
        case .invalidSMBUser: "Enter only the SMB account name. macOS will ask for the password."
        case .smbShareRequired: "Enter a share name or use Browse & Mount to choose one from the server."
        case .duplicate: "An existing share uses this protocol, server and share path."
        case .connected: "Disconnect this share before changing its connection settings or removing it."
        case .busy: "Wait for the share operation to finish."
        case .unknownMountState: "Could not read the current mount state. Try again after macOS reports its volumes."
        }
    }
}

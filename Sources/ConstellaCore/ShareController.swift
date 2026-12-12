import Combine
import Darwin
import Foundation

public enum ShareStatus: Equatable, Sendable {
    case disconnected, paused, connecting, disconnecting
    case mounted(String), unreachable(String), failed(String)
}

public struct ShareConnectionEvent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case connected, unreachable, disconnected, restored, failed(String)
    }

    public let shareID: UUID
    public let shareName: String
    public let kind: Kind
}

public struct ShareConnectionDetails {
    public enum AddressRole: Sendable {
        case primary, backup
    }

    public let server: String
    public let addressRole: AddressRole?
    public let path: String
    public let negotiatedVersion: String?
}

public struct ShareConnectionAttempt {
    public let finishedAt: Date
    public let error: String?
}

public struct ShareConnectionTestResult: Sendable {
    public let endpoint: Endpoint
    public let addressRole: ShareConnectionDetails.AddressRole
    public let mountInfo: NetworkMountInfo?
    public let error: String?
}

@MainActor
public final class ShareController: ObservableObject {
    @Published public private(set) var settings = ShareSettings()
    @Published public private(set) var statuses: [UUID: ShareStatus] = [:]
    @Published public private(set) var storageError: String?
    @Published public private(set) var systemError: String?

    private let store: any ShareStore
    private let system: any MountSystem
    private let now: () -> Date
    private let connectionEventSubject = PassthroughSubject<ShareConnectionEvent, Never>()
    private var settledStatuses: [UUID: ShareStatus] = [:]
    private var storeLoaded = false
    private var volumes: [UUID: MountedShare] = [:]
    private var mountEndpoints: [UUID: Endpoint] = [:]
    private var connectionAttempts: [UUID: ShareConnectionAttempt] = [:]
    private var connectionTasks: [UUID: Task<String?, Never>] = [:]
    private var operations: Set<UUID> = []
    private var testedShare: Share?
    private var browsingSMBHost: String?
    private var uncertain: Set<UUID> = []
    private var probeRecords: [UUID: UUID] = [:]
    private var unreachable: Set<UUID> = []
    @Published private var mountInfo: [MountedShare: NetworkMountInfo] = [:]
    private var mountGeneration = UUID()
    private var mountInfoCheckRunning = false
    private var ejectIntents: [UUID: Date] = [:]
    private var retryAfter: [UUID: Date] = [:]
    private var errors: [UUID: String] = [:]
    private var busyDisconnects: Set<UUID> = []

    public init(store: any ShareStore, system: any MountSystem, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.system = system
        self.now = now
        do {
            settings = try store.load()
            storeLoaded = true
        } catch {
            storageError = "Could not load saved shares. \(error.localizedDescription)"
        }
        reconcile()
    }

    public var connectionEvents: AnyPublisher<ShareConnectionEvent, Never> {
        connectionEventSubject.eraseToAnyPublisher()
    }

    public func save(_ input: Share) throws {
        let share = try input.validated()
        guard reconcile() else { throw ShareError.unknownMountState }
        var updated = settings
        let existing = updated.shares.firstIndex { $0.id == share.id }
        let connectionChanged = existing.map { !share.connectionMatches(updated.shares[$0]) } ?? false
        if existing != nil {
            guard !operations.contains(share.id) else { throw ShareError.busy }
            if volumes[share.id] != nil || uncertain.contains(share.id) {
                guard !connectionChanged else { throw ShareError.connected }
            }
        }
        guard !updated.shares.contains(where: {
            $0.id != share.id && sharesOverlap($0, share)
        }) else { throw ShareError.duplicate }

        if let existing {
            updated.shares[existing] = share
        } else {
            updated.shares.append(share)
        }
        try commit(updated)
        if connectionChanged { connectionAttempts[share.id] = nil }
        errors[share.id] = nil
        retryAfter[share.id] = nil
        refresh()
    }

    public func remove(_ id: UUID) throws {
        guard reconcile() else { throw ShareError.unknownMountState }
        guard !operations.contains(id), !uncertain.contains(id) else { throw ShareError.busy }
        guard volumes[id] == nil else { throw ShareError.connected }
        var updated = settings
        updated.shares.removeAll { $0.id == id }
        updated.paused.remove(id)
        try commit(updated)
        errors[id] = nil
        connectionAttempts[id] = nil
        settledStatuses[id] = nil
        retryAfter[id] = nil
        ejectIntents[id] = nil
        busyDisconnects.remove(id)
        publish()
    }

    public func connect(_ id: UUID) async {
        await connect(id, interactive: true)
    }

    public func connectForFinder(_ id: UUID) async -> String? {
        let path: String?
        if let pending = connectionTasks[id] {
            path = await pending.value
        } else {
            path = await connect(id, interactive: true)
        }
        guard let path, reconcile(), statuses[id] == .mounted(path) else { return nil }
        return path
    }

    public func testConnection(_ input: Share, forceSMBSignIn: Bool = false) async throws -> ShareConnectionTestResult {
        if input.connectionProtocol == .smb, input.exportPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ShareError.smbShareRequired
        }
        let share = try input.validatedConnection()
        let requestSignIn = forceSMBSignIn && share.connectionProtocol == .smb
        let endpoints = share.endpoints
        let primary = endpoints[0]
        let relatedIDs = settings.shares.filter { sharesOverlap($0, share) }.map(\.id) + [share.id]
        guard testedShare == nil, !isBeingBrowsed(share), relatedIDs.allSatisfy({
            !operations.contains($0) && !uncertain.contains($0) && connectionTasks[$0] == nil
        }) else { throw ShareError.busy }
        testedShare = share
        // An all-mount nfsstat report can conflate two mounts of the same export.
        mountGeneration = UUID()
        defer {
            testedShare = nil
            refreshMountInfo()
        }

        do {
            return try await testMount(primary, for: share, role: .primary, forceSMBSignIn: requestSignIn)
        } catch {
            guard !requestSignIn, let error = error as? MountError,
                  endpoints.count == 2, await shouldTryBackup(after: error, primary: primary),
                  let mounts = try? system.mountedShares(),
                  !relatedIDs.contains(where: { id in volumes[id].map(mounts.contains) == true }),
                  !mounts.contains(where: { mount in
                      mount.endpoint.map { endpoint in endpoints.contains(where: endpoint.matches) } == true
                  })
            else {
                return .init(endpoint: primary, addressRole: .primary, mountInfo: nil,
                             error: errorMessage(error, for: share))
            }
        }

        let backup = endpoints[1]
        do {
            return try await testMount(backup, for: share, role: .backup)
        } catch {
            return .init(endpoint: backup, addressRole: .backup, mountInfo: nil,
                         error: errorMessage(error, for: share))
        }
    }

    public func browseSMBShares(_ input: Share) async throws -> [Endpoint] {
        let host = try Endpoint.normalize(host: input.host)
        var share = input
        share.host = host
        share.fileProtocol = .smb
        share.smbUser = try Share.normalizeSMBUser(input.smbUser)
        let related = settings.shares.filter {
            $0.connectionProtocol == .smb && $0.endpoints.contains { $0.host == host }
        }
        guard browsingSMBHost == nil,
              testedShare?.endpoints.contains(where: { $0.fileProtocol == .smb && $0.host == host }) != true,
              !related.contains(where: {
                  operations.contains($0.id) || connectionTasks[$0.id] != nil || uncertain.contains($0.id)
              }) else { throw ShareError.busy }
        browsingSMBHost = host
        var keepReservation = false
        defer {
            if !keepReservation { browsingSMBHost = nil }
            refresh()
        }
        do {
            // A server-only URL tells NetFS to show macOS's native volume chooser.
            let server = Endpoint(host: host, path: "", fileProtocol: .smb)
            let paths = try await system.mount(server, version: .automatic, readOnly: share.readOnly,
                                               interactive: true, localLocks: false, normalizeNames: false,
                                               smbUser: share.smbUser)
            let mounted = try system.mountedShares()
            let selected = paths.compactMap { path in
                mounted.first { $0.path == path && $0.accepts(share) }?.endpoint
            }
            let endpoints = selected.reduce(into: [Endpoint]()) { unique, candidate in
                if !unique.contains(where: candidate.matches) { unique.append(candidate) }
            }
            guard !endpoints.isEmpty else { throw MountError.noVolume }
            return endpoints
        } catch let error as MountError {
            if error.isUserCancelled { return [] }
            keepReservation = error.isStillRunning
            throw SMBBrowseError(message: error.description(for: .smb))
        }
    }

    @discardableResult
    public func disconnect(_ id: UUID, forceIfMatching expected: MountedShare? = nil) async -> String? {
        guard !operations.contains(id) else { return ShareError.busy.localizedDescription }
        guard !isBeingTested(id), settings.shares.first(where: { $0.id == id }).map(isBeingBrowsed) != true else {
            return ShareError.busy.localizedDescription
        }
        guard reconcile() else { return ShareError.unknownMountState.localizedDescription }
        guard let volume = volumes[id] else { return nil }
        if let expected, expected != volume { return MountError.volumeChanged.localizedDescription }
        operations.insert(id)
        errors[id] = nil
        statuses[id] = .disconnecting
        defer {
            operations.remove(id)
            reconcile()
            publish()
        }

        do {
            try await system.unmount(volume, force: expected != nil)
            hold(id)
            return nil
        } catch {
            if case .system(EBUSY)? = error as? MountError { busyDisconnects.insert(id) }
            let message = error.localizedDescription
            errors[id] = message
            return message
        }
    }

    public func forceDisconnectCandidate(for id: UUID) -> MountedShare? {
        guard !operations.contains(id) else { return nil }
        if case .unreachable? = statuses[id] { return volumes[id] }
        return busyDisconnects.contains(id) ? volumes[id] : nil
    }

    public func volumeWillUnmount(at path: String) {
        if let id = volumes.first(where: { $0.value.path == path })?.key {
            ejectIntents[id] = now().addingTimeInterval(30)
        }
    }

    public func volumeDidUnmount(at path: String) {
        // Reconciliation also handles disappearance before this notification arrives.
        if volumes.values.contains(where: { $0.path == path }) {
            reconcile()
        }
        publish()
    }

    public func refresh() {
        guard reconcile() else { return }
        refreshMountInfo()
        let timestamp = now()
        for share in settings.shares {
            let id = share.id
            guard !operations.contains(id), !isBeingTested(id), !isBeingBrowsed(share) else { continue }
            if let volume = volumes[id] {
                probe(volume, for: share)
            } else if share.autoConnect && !settings.paused.contains(id) && !uncertain.contains(id) &&
                        (retryAfter[id] ?? .distantPast) <= timestamp {
                retryAfter[id] = timestamp.addingTimeInterval(30)
                Task { await connect(id, interactive: false) }
            }
        }
    }

    public func volumePath(for id: UUID) -> String? { volumes[id]?.path }
    public func lastError(for id: UUID) -> String? { errors[id] }
    public func canConnect(_ id: UUID) -> Bool {
        !uncertain.contains(id) && systemError == nil &&
            settings.shares.first(where: { $0.id == id }).map(isBeingBrowsed) != true
    }
    public func lastConnectionAttempt(for id: UUID) -> ShareConnectionAttempt? { connectionAttempts[id] }

    public func connectionDetails(for id: UUID) -> ShareConnectionDetails? {
        guard let volume = volumes[id], let share = settings.shares.first(where: { $0.id == id }) else { return nil }
        let source = volume.endpoint
        let host = (mountEndpoints[id] ?? source)?.host
        let addressRole: ShareConnectionDetails.AddressRole?
        switch host {
        case share.host: addressRole = .primary
        case share.backupHost where !share.backupHost.isEmpty: addressRole = .backup
        default: addressRole = nil
        }
        return ShareConnectionDetails(server: source?.host ?? host ?? share.host, addressRole: addressRole,
                                      path: volume.path, negotiatedVersion: mountInfo[volume]?.version)
    }

    public func protocolLabel(for share: Share) -> String {
        if let volume = volumes[share.id], let version = mountInfo[volume]?.version {
            return "\(share.connectionProtocol.title) \(version)"
        }
        return share.protocolLabel
    }

    @discardableResult
    private func connect(_ id: UUID, interactive: Bool) async -> String? {
        guard connectionTasks[id] == nil, !isBeingTested(id) else { return nil }
        let task = Task {
            // Release the slot before another request can observe the completed attempt.
            defer { connectionTasks[id] = nil }
            return await performConnection(id, interactive: interactive)
        }
        connectionTasks[id] = task
        return await task.value
    }

    private func performConnection(_ id: UUID, interactive: Bool) async -> String? {
        guard !operations.contains(id), !uncertain.contains(id), reconcile(),
              let share = settings.shares.first(where: { $0.id == id }), !isBeingBrowsed(share) else { return nil }
        if let volume = volumes[id] {
            return interactive && statuses[id] == .mounted(volume.path) ? volume.path : nil
        }
        if !interactive {
            guard share.autoConnect && !settings.paused.contains(id) else { return nil }
        }
        operations.insert(id)
        errors[id] = nil
        statuses[id] = .connecting
        let hadPreviousFailure = connectionAttempts[id]?.error != nil
        defer {
            operations.remove(id)
            retryAfter[id] = now().addingTimeInterval(30)
            publish()
            if let error = connectionAttempts[id]?.error, interactive || !hadPreviousFailure {
                connectionEventSubject.send(.init(shareID: id, shareName: share.name, kind: .failed(error)))
            }
        }

        do {
            guard let primary = share.endpoints.first else { throw ShareError.invalidHost(share.host) }
            do {
                try await mount(primary, share: share, interactive: interactive)
            } catch let error as MountError where share.endpoints.count == 2 {
                guard await shouldTryBackup(after: error, primary: primary) else { throw error }
                guard reconcile() else { throw error }
                if volumes[id] == nil {
                    try await mount(share.endpoints[1], share: share, interactive: interactive)
                }
            }
        } catch {
            if let mountError = error as? MountError, mountError.isStillRunning {
                uncertain.insert(id)
            }
            if !reconcile() || volumes[id] == nil {
                errors[id] = errorMessage(error, for: share)
            }
        }
        let connectionError = errors[id]
        connectionAttempts[id] = .init(finishedAt: now(), error: connectionError)
        guard connectionError == nil, let volume = volumes[id] else { return nil }
        refreshMountInfo()
        if interactive, settings.paused.contains(id) {
            var updated = settings
            updated.paused.remove(id)
            do {
                try commit(updated)
            } catch {
                errors[id] = error.localizedDescription
            }
        }
        return volume.path
    }

    private func mount(_ endpoint: Endpoint, share: Share, interactive: Bool) async throws {
        let paths = try await system.mount(endpoint, version: share.version, readOnly: share.readOnly,
                                           interactive: interactive, localLocks: share.usesLocalLocks,
                                           normalizeNames: share.usesNameNormalization, smbUser: share.smbUser)
        guard reconcile() else { throw MountError.noVolume }
        if volumes[share.id] == nil, !paths.isEmpty {
            let mounts = try system.mountedShares()
            let assigned = Set(volumes.values.map(\.path))
            if let volume = mounts.first(where: {
                paths.contains($0.path) && !assigned.contains($0.path) && $0.accepts(share)
            }) {
                volumes[share.id] = volume
                mountEndpoints[share.id] = endpoint
                mountGeneration = UUID()
            }
        }
        guard volumes[share.id] != nil else { throw MountError.noVolume }
    }

    private func testMount(_ endpoint: Endpoint, for share: Share,
                           role: ShareConnectionDetails.AddressRole,
                           forceSMBSignIn: Bool = false) async throws -> ShareConnectionTestResult {
        let info = try await system.testMount(endpoint, version: share.version, localLocks: share.usesLocalLocks,
                                              normalizeNames: share.usesNameNormalization, smbUser: share.smbUser,
                                              forceSMBSignIn: forceSMBSignIn)
        let error = info?.isUnresponsive == true ? "macOS mounted the export, but the NFS server is not responding." : nil
        return .init(endpoint: endpoint, addressRole: role, mountInfo: info, error: error)
    }

    private func errorMessage(_ error: Error, for share: Share) -> String {
        (error as? MountError)?.description(for: share.connectionProtocol) ?? error.localizedDescription
    }

    private func shouldTryBackup(after error: MountError, primary: Endpoint) async -> Bool {
        guard error.mayTryBackup else { return false }
        if error.needsReachabilityCheck { return await !system.isReachable(primary) }
        if primary.fileProtocol == .smb, case .system(ETIMEDOUT) = error {
            return await !system.isReachable(primary)
        }
        return true
    }

    private func isBeingTested(_ id: UUID) -> Bool {
        guard let testedShare else { return false }
        return testedShare.id == id || settings.shares.contains {
            $0.id == id && sharesOverlap($0, testedShare)
        }
    }

    private func isBeingBrowsed(_ share: Share) -> Bool {
        guard share.connectionProtocol == .smb, let browsingSMBHost else { return false }
        return share.endpoints.contains { $0.host == browsingSMBHost }
    }

    private func sharesOverlap(_ lhs: Share, _ rhs: Share) -> Bool {
        lhs.id == rhs.id || lhs.endpoints.contains { endpoint in rhs.endpoints.contains(where: endpoint.matches) }
    }

    private func probe(_ volume: MountedShare, for share: Share) {
        let id = share.id
        guard probeRecords[id] == nil else { return }
        let endpoint = volume.endpoint ?? share.endpoints.first
        guard let endpoint else { return }
        let token = UUID()
        probeRecords[id] = token
        Task {
            let reachable = await system.isReachable(endpoint)
            guard probeRecords[id] == token else { return }
            probeRecords[id] = nil
            guard volumes[id] == volume else { return }
            if reachable { unreachable.remove(id) } else { unreachable.insert(id) }
            publish()
        }
    }

    private func refreshMountInfo() {
        guard testedShare == nil, !mountInfoCheckRunning, !volumes.isEmpty else { return }
        let candidates = volumes.values.filter { $0.fileProtocol == .nfs || mountInfo[$0] == nil }
        guard !candidates.isEmpty else { return }
        let generation = mountGeneration
        mountInfoCheckRunning = true
        Task {
            let reported = await system.mountInfo(for: candidates)
            mountInfoCheckRunning = false
            guard generation == mountGeneration else {
                refreshMountInfo()
                return
            }
            guard let reported else { return }
            let mounted = Set(volumes.values)
            var updated = mountInfo.filter { $0.key.fileProtocol == .smb && mounted.contains($0.key) }
            updated.merge(reported.filter { mounted.contains($0.key) }) { _, new in new }
            if mountInfo != updated { mountInfo = updated }
            publish()
        }
    }

    @discardableResult
    private func reconcile() -> Bool {
        let mounts: [MountedShare]
        do {
            mounts = try system.mountedShares()
            systemError = nil
        } catch {
            systemError = "Could not read macOS mount state. \(error.localizedDescription)"
            return false
        }

        let before = volumes
        let timestamp = now()
        ejectIntents = ejectIntents.filter { $0.value >= timestamp }
        var matched: [UUID: MountedShare] = [:]
        var usedPaths = Set<String>()
        for share in settings.shares {
            let id = share.id
            if let previous = before[id], mounts.contains(previous) {
                matched[id] = previous
            } else if before[id] != nil, ejectIntents.removeValue(forKey: id) != nil,
                      !operations.contains(id) {
                hold(id)
            } else {
                matched[id] = mounts.first {
                    guard !usedPaths.contains($0.path), let endpoint = $0.endpoint,
                          $0.accepts(share) else { return false }
                    return share.endpoints.contains(where: endpoint.matches)
                }
            }
            if let match = matched[id] {
                usedPaths.insert(match.path)
                if uncertain.remove(id) != nil { errors[id] = nil }
            }
            if before[id] != matched[id] {
                unreachable.remove(id)
                probeRecords[id] = nil
                busyDisconnects.remove(id)
                mountEndpoints[id] = nil
            }
        }
        if before != matched {
            mountGeneration = UUID()
            let mounted = Set(matched.values)
            mountInfo = mountInfo.filter { mounted.contains($0.key) }
        }
        volumes = matched
        publish()
        return true
    }

    private func hold(_ id: UUID) {
        var updated = settings
        updated.paused.insert(id)
        do {
            try commit(updated)
        } catch {
            // Keep the user's intent for this session even if disk persistence fails.
            settings = updated
            errors[id] = error.localizedDescription
        }
    }

    private func commit(_ updated: ShareSettings) throws {
        guard storeLoaded else {
            throw CocoaError(.fileReadCorruptFile)
        }
        do {
            try store.save(updated)
            settings = updated
            storageError = nil
        } catch {
            storageError = "Could not save share settings. \(error.localizedDescription)"
            throw error
        }
    }

    private func publish() {
        var updated: [UUID: ShareStatus] = [:]
        var events: [ShareConnectionEvent] = []
        for share in settings.shares {
            let id = share.id
            if operations.contains(id) {
                updated[id] = statuses[id]
                continue
            }
            let status: ShareStatus
            if let volume = volumes[id] {
                let unresponsive = unreachable.contains(id) || mountInfo[volume]?.isUnresponsive == true
                status = unresponsive ? .unreachable(volume.path) : .mounted(volume.path)
            } else if let error = errors[id] {
                status = .failed(error)
            } else {
                status = settings.paused.contains(id) ? .paused : .disconnected
            }
            updated[id] = status
            guard let previous = settledStatuses.updateValue(status, forKey: id) else { continue }
            let kind: ShareConnectionEvent.Kind
            switch (previous, status) {
            case (.disconnected, .mounted), (.paused, .mounted), (.failed, .mounted):
                kind = .connected
            case (.mounted, .unreachable):
                kind = .unreachable
            case (.mounted, .disconnected) where !settings.paused.contains(id):
                kind = .disconnected
            case (.unreachable, .mounted):
                kind = .restored
            default:
                continue
            }
            events.append(.init(shareID: id, shareName: share.name, kind: kind))
        }
        if statuses != updated { statuses = updated }
        events.forEach(connectionEventSubject.send)
    }
}

private struct SMBBrowseError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

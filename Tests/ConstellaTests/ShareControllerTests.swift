import Darwin
import Foundation
import Testing
@testable import ConstellaCore

@MainActor
struct ShareControllerTests {
    @Test func doesNotGuessTheVersionWhenMacOSOmitsItsMountReport() async throws {
        let (controller, system, _) = fixture()
        let result = try await controller.testConnection(makeShare())
        #expect(system.testAttempts.count == 1)
        #expect(result.error == nil)
        #expect(result.mountInfo == nil)
    }

    @Test func reportsAnUnresponsiveTestMountWithoutTryingTheBackup() async throws {
        let (controller, system, _) = fixture()
        system.testInfo = .init(isUnresponsive: true, version: "3", transport: "TCP")
        let result = try await controller.testConnection(makeShare())
        #expect(result.error != nil)
        #expect(result.mountInfo?.version == "3")
        #expect(system.testAttempts.map(\.endpoint.host) == ["primary"])
    }

    @Test func connectionTestUsesUnsavedSettingsWithoutChangingTheMountedShare() async throws {
        let saved = makeShare(auto: true)
        let (controller, system, store) = fixture(saved)
        await controller.connect(saved.id)
        let existing = system.volumes
        var events: [ShareConnectionEvent] = []
        let subscription = controller.connectionEvents.sink { events.append($0) }
        defer { subscription.cancel() }

        let draft = Share(id: saved.id, host: " TEST.EXAMPLE. ", exportPath: "/media/",
                          version: .v3, localLocks: true, normalizeNames: true)
        system.testInfo = .init(isUnresponsive: false, version: "3", transport: "TCP")
        let result = try await controller.testConnection(draft)

        #expect(result.endpoint == .init(host: "test.example", path: "/media"))
        #expect(result.addressRole == .primary)
        #expect(result.mountInfo == system.testInfo)
        #expect(result.error == nil)
        let attempt = try #require(system.testAttempts.first)
        #expect(attempt.version == .v3)
        #expect(attempt.localLocks)
        #expect(attempt.normalizeNames)
        #expect(system.volumes == existing)
        #expect(system.unmounts.isEmpty)
        #expect(controller.settings == store.value)
        #expect(store.value.shares == [saved])
        #expect(controller.lastConnectionAttempt(for: saved.id)?.error == nil)
        #expect(events.isEmpty)
    }

    @Test func connectionTestReportsNegotiatedVersionOnTheBackup() async throws {
        let draft = makeShare()
        let (controller, system, _) = fixture()
        system.failures["primary"] = .system(ETIMEDOUT)
        system.testInfo = .init(isUnresponsive: false, version: "4.0", transport: "TCP")

        let result = try await controller.testConnection(draft)

        #expect(system.testAttempts.map(\.endpoint.host) == ["primary", "backup"])
        #expect(system.testAttempts.map(\.version) == [.automatic, .automatic])
        #expect(result.endpoint.host == "backup")
        #expect(result.addressRole == .backup)
        #expect(result.mountInfo?.version == "4.0")
        #expect(result.error == nil)
        #expect(controller.settings.shares.isEmpty)
    }

    @Test(arguments: [EACCES, EPROGUNAVAIL, EINPROGRESS])
    func connectionTestShowsPrimaryErrorsWithoutMountingTheBackup(_ code: Int32) async throws {
        let share = makeShare()
        let (controller, system, _) = fixture(share)
        system.failures["primary"] = .system(code)
        let result = try await controller.testConnection(share)
        #expect(result.error == MountError.system(code).localizedDescription)
        #expect(result.addressRole == .primary)
        #expect(system.testAttempts.map(\.endpoint.host) == ["primary"])
        #expect(controller.lastError(for: share.id) == nil)
    }

    @Test func connectionTestDoesNotUseBackupWhileOriginalMountExists() async throws {
        let share = makeShare()
        let (controller, system, _) = fixture(share)
        await controller.connect(share.id)
        system.failures["primary"] = .system(ETIMEDOUT)
        let result = try await controller.testConnection(share)
        #expect(result.error == MountError.system(ETIMEDOUT).localizedDescription)
        #expect(system.testAttempts.map(\.endpoint.host) == ["primary"])
        #expect(system.volumes.count == 1)
        #expect(system.unmounts.isEmpty)
    }

    @Test func connectionTestSerializesMountsForAnOverlappingShare() async throws {
        let saved = makeShare(auto: true)
        var draft = saved
        draft.id = UUID()
        let (controller, system, _) = fixture(saved)
        system.delayedHosts = ["primary"]
        let test = Task { try await controller.testConnection(draft) }
        try await waitUntil { system.pending["primary"] != nil }
        controller.refresh()
        await controller.connect(saved.id)
        #expect(system.attempts.isEmpty)
        await #expect(throws: ShareError.busy) { try await controller.testConnection(saved) }
        system.delayedHosts = []
        system.pending.removeValue(forKey: "primary")?.resume()
        _ = try await test.value
        await controller.connect(saved.id)
        #expect(system.attempts.map(\.endpoint.host) == ["primary"])
    }

    @Test func primaryMountPassesSettingsWithoutTryingBackup() async throws {
        let share = Share(name: "Media", host: "primary", backupHost: "backup", exportPath: "/export",
                          version: .v41, readOnly: true)
        let (controller, system, _) = fixture(share)
        let path = await controller.connectForFinder(share.id)
        #expect(path == "/Volumes/primary")
        #expect(controller.connectionDetails(for: share.id)?.addressRole == .primary)
        #expect(system.attempts.map(\.endpoint.host) == ["primary"])
        #expect(system.attempts.first?.version == .v41)
        #expect(system.attempts.first?.readOnly == true)
        #expect(system.attempts.first?.interactive == true)
        #expect(system.attempts.first?.localLocks == false)
        #expect(controller.statuses[share.id] == .mounted("/Volumes/primary"))
    }

    @Test func mountOptionsArePassedToBothNFS3Addresses() async {
        let share = Share(name: "Media", host: "primary", backupHost: "backup", exportPath: "/export",
                          version: .v3, localLocks: true, normalizeNames: true)
        let (controller, system, _) = fixture(share)
        system.failures["primary"] = .system(ENETUNREACH)
        await controller.connect(share.id)
        #expect(system.attempts.map(\.endpoint.host) == ["primary", "backup"])
        #expect(system.attempts.map(\.localLocks) == [true, true])
        #expect(system.attempts.map(\.normalizeNames) == [true, true])
    }

    @Test func changingNameNormalizationRequiresDisconnect() async throws {
        let share = makeShare()
        let (controller, system, store) = fixture(share)
        await controller.connect(share.id)
        var edited = share
        edited.normalizeNames = true

        #expect(throws: ShareError.connected) { try controller.save(edited) }
        #expect(store.value.shares == [share])
        await controller.disconnect(share.id)

        try controller.save(edited)
        await controller.connect(edited.id)
        #expect(system.attempts.map(\.normalizeNames) == [false, true])
    }

    @Test func backupIsUsedOnlyAfterRecognizedConnectionFailure() async throws {
        let share = makeShare()
        let clock = Clock()
        let (controller, system, _) = fixture(share, now: { clock.date })
        let volume = MountedShare(path: "/Volumes/backup", source: "192.0.2.1:/export")
        system.mountSources["backup"] = volume.source
        system.mountReport[volume] = NFSMountInfo(isUnresponsive: false, version: "3")
        system.failures["primary"] = .system(ENETUNREACH)
        let path = await controller.connectForFinder(share.id)
        #expect(system.attempts.map(\.endpoint.host) == ["primary", "backup"])
        #expect(path == volume.path)
        #expect(controller.lastConnectionAttempt(for: share.id)?.finishedAt == clock.date)
        #expect(controller.lastConnectionAttempt(for: share.id)?.error == nil)
        try await waitUntil { controller.connectionDetails(for: share.id)?.nfsVersion == "3" }
        let details = try #require(controller.connectionDetails(for: share.id))
        #expect(details.server == "192.0.2.1")
        #expect(details.addressRole == .backup)
        #expect(details.path == volume.path)
        system.failures = [:]
        controller.refresh()
        await controller.connect(share.id)
        #expect(system.attempts.count == 2)
        #expect(controller.volumePath(for: share.id) == "/Volumes/backup")
    }

    @Test(arguments: [EACCES, ENOENT, EINPROGRESS])
    func errorsDoNotTriggerBackup(_ code: Int32) async {
        let share = makeShare()
        let (controller, system, _) = fixture(share)
        system.failures["primary"] = .system(code)
        let path = await controller.connectForFinder(share.id)
        #expect(path == nil)
        #expect(system.attempts.map(\.endpoint.host) == ["primary"])
        #expect(controller.lastError(for: share.id) != nil)
        #expect(controller.lastConnectionAttempt(for: share.id)?.error == controller.lastError(for: share.id))
        if code == EINPROGRESS {
            await controller.connect(share.id)
            #expect(system.attempts.count == 1)
        }
    }

    @Test(arguments: [Int32(-6602), EPROGUNAVAIL])
    func ambiguousMountFailuresOnlyFallBackWhenTransportIsUnavailable(_ code: Int32) async {
        let share = makeShare()
        let (controller, system, _) = fixture(share)
        system.failures["primary"] = .system(code)
        await controller.connect(share.id)
        #expect(system.attempts.map(\.endpoint.host) == ["primary"])
        #expect(controller.lastError(for: share.id) == MountError.system(code).localizedDescription)
        system.unreachableHosts.insert("primary")
        await controller.connect(share.id)
        #expect(system.attempts.map(\.endpoint.host) == ["primary", "primary", "backup"])
    }

    @Test func manualDisconnectPausesUntilExplicitConnectEvenAfterRestart() async {
        let share = makeShare(auto: true)
        let (controller, system, store) = fixture(share)
        await controller.connect(share.id)
        await controller.disconnect(share.id)
        #expect(store.value.paused.contains(share.id))
        #expect(controller.statuses[share.id] == .paused)
        let restarted = ShareController(store: store, system: system)
        restarted.refresh()
        await Task.yield()
        #expect(restarted.statuses[share.id] == .paused)
        #expect(system.attempts.count == 1)
        await restarted.connect(share.id)
        #expect(!store.value.paused.contains(share.id))
        #expect(system.attempts.count == 2)
    }

    @Test func unsuccessfulManualReconnectKeepsAutomaticMountPaused() async {
        let share = makeShare(auto: true)
        let (controller, system, store) = fixture(share)
        await controller.connect(share.id)
        await controller.disconnect(share.id)
        system.failures["primary"] = .system(EACCES)
        await controller.connect(share.id)
        #expect(store.value.paused.contains(share.id))
        #expect(controller.volumePath(for: share.id) == nil)
    }

    @Test func finderEjectPausesButUnexpectedDisappearanceReconnects() async throws {
        let share = makeShare(auto: true)
        let (controller, system, store) = fixture(share)
        await controller.connect(share.id)
        controller.volumeWillUnmount(at: "/Volumes/primary")
        system.volumes = []
        controller.volumeDidUnmount(at: "/Volumes/primary")
        controller.refresh()
        #expect(store.value.paused.contains(share.id))
        #expect(controller.statuses[share.id] == .paused)
        await controller.connect(share.id)
        system.volumes = []
        controller.volumeDidUnmount(at: "/Volumes/primary")
        #expect(!store.value.paused.contains(share.id))
        let restarted = ShareController(store: store, system: system)
        restarted.refresh()
        try await waitUntil { system.attempts.count == 3 && restarted.volumePath(for: share.id) != nil }
        #expect(system.attempts.last?.interactive == false)
    }

    @Test func cancelledFinderEjectDoesNotPauseLaterDisappearance() async throws {
        let now = Clock()
        let share = makeShare()
        let (controller, system, store) = fixture(share, now: { now.date })
        await controller.connect(share.id)
        controller.volumeWillUnmount(at: "/Volumes/primary")
        now.date = now.date.addingTimeInterval(31)
        system.volumes = []
        controller.refresh()
        #expect(!store.value.paused.contains(share.id))
        #expect(controller.statuses[share.id] == .disconnected)
    }

    @Test func aConnectedVolumeRemainsMountedWhileServerIsUnreachable() async throws {
        let share = makeShare(auto: true)
        let (controller, system, _) = fixture(share)
        var events: [ShareConnectionEvent] = []
        let subscription = controller.connectionEvents.sink { events.append($0) }
        defer { subscription.cancel() }
        await controller.connect(share.id)
        system.unreachableHosts.insert("primary")
        controller.refresh()
        try await waitUntil { controller.statuses[share.id] == .unreachable("/Volumes/primary") }
        #expect(await controller.connectForFinder(share.id) == nil)
        #expect(system.attempts.count == 1)
        #expect(system.unmounts.isEmpty)
        system.unreachableHosts = []
        controller.refresh()
        try await waitUntil { controller.statuses[share.id] == .mounted("/Volumes/primary") }
        #expect(events.map(\.kind) == [.connected, .unreachable, .restored])
        #expect(events.allSatisfy { $0.shareID == share.id && $0.shareName == share.name })
    }

    @Test func manualEjectsAreQuietButUnexpectedVolumeRemovalIsReported() async throws {
        let share = makeShare()
        let (controller, system, _) = fixture(share)
        var events: [ShareConnectionEvent.Kind] = []
        let subscription = controller.connectionEvents.sink { events.append($0.kind) }
        defer { subscription.cancel() }

        await controller.connect(share.id)
        await controller.disconnect(share.id)
        await controller.connect(share.id)
        let path = try #require(controller.volumePath(for: share.id))
        controller.volumeWillUnmount(at: path)
        system.volumes = []
        controller.volumeDidUnmount(at: path)
        #expect(controller.statuses[share.id] == .paused)
        #expect(events == [.connected, .connected])

        await controller.connect(share.id)
        system.volumes = []
        controller.volumeDidUnmount(at: path)
        controller.refresh()
        #expect(events == [.connected, .connected, .connected, .disconnected])
    }

    @Test func automaticFailuresAreReportedOnceUntilTheNextSuccessfulConnection() async throws {
        let share = makeShare(auto: true)
        let clock = Clock()
        let (controller, system, _) = fixture(share, now: { clock.date })
        var events: [ShareConnectionEvent.Kind] = []
        let subscription = controller.connectionEvents.sink { events.append($0.kind) }
        defer { subscription.cancel() }

        system.failures["primary"] = .system(EACCES)
        let failure = ShareConnectionEvent.Kind.failed(MountError.system(EACCES).localizedDescription)
        controller.refresh()
        try await waitUntil { events == [failure] }

        clock.date = clock.date.addingTimeInterval(31)
        controller.refresh()
        try await waitUntil { controller.lastConnectionAttempt(for: share.id)?.finishedAt == clock.date }
        #expect(events == [failure])
        await controller.connect(share.id)
        #expect(events == [failure, failure])

        system.failures = [:]
        await controller.connect(share.id)
        #expect(events == [failure, failure, .connected])

        system.volumes = []
        system.failures["primary"] = .system(EACCES)
        clock.date = clock.date.addingTimeInterval(31)
        controller.refresh()
        try await waitUntil { events == [failure, failure, .connected, .disconnected, failure] }
    }

    @Test func kernelOutageTakesPrecedenceOverAReachableTCPPort() async throws {
        let share = makeShare(auto: true)
        let (controller, system, _) = fixture(share)
        await controller.connect(share.id)
        let volume = try #require(system.volumes.first)
        system.mountReport[volume] = NFSMountInfo(isUnresponsive: true, version: "3")
        controller.refresh()
        try await waitUntil { controller.statuses[share.id] == .unreachable("/Volumes/primary") }
        #expect(system.unreachableHosts.isEmpty)
        #expect(system.attempts.count == 1)
        #expect(system.unmounts.isEmpty)

        system.mountReport = [:]
        controller.refresh()
        try await waitUntil { controller.statuses[share.id] == .mounted("/Volumes/primary") }
    }

    @Test func disabledAutomaticModeDoesNotMountOnRefresh() async {
        let share = makeShare()
        let (controller, system, _) = fixture(share)
        controller.refresh()
        await Task.yield()
        #expect(system.attempts.isEmpty)
    }

    @Test func finderShortcutRequiresAVolumeInTheMountTable() async {
        let share = makeShare()
        let (controller, system, _) = fixture(share)
        system.missingMountHosts.insert("primary")

        #expect(await controller.connectForFinder(share.id) == nil)
        #expect(controller.connectionDetails(for: share.id) == nil)
        #expect(controller.lastConnectionAttempt(for: share.id)?.error == MountError.noVolume.localizedDescription)
        #expect(system.attempts.map(\.endpoint.host) == ["primary"])
    }

    @Test func ignoresAnOldMountReportWhenTheSamePathRemounts() async throws {
        let share = makeShare()
        let (controller, system, _) = fixture(share)
        system.delayMountReport = true
        defer {
            system.delayMountReport = false
            system.completeMountReport(nil)
        }
        await controller.connect(share.id)
        let volume = try #require(system.volumes.first)
        try await waitUntil { system.pendingMountReport != nil }

        await controller.disconnect(share.id)
        #expect(controller.connectionDetails(for: share.id) == nil)
        await controller.connect(share.id)
        #expect(system.volumes == [volume])
        system.completeMountReport([volume: NFSMountInfo(isUnresponsive: true, version: "3")])

        try await waitUntil { system.pendingMountReport != nil }
        #expect(controller.statuses[share.id] == .mounted(volume.path))
        #expect(controller.connectionDetails(for: share.id)?.nfsVersion == nil)
        system.completeMountReport([volume: NFSMountInfo(isUnresponsive: false, version: "4.0")])
        try await waitUntil { controller.connectionDetails(for: share.id)?.nfsVersion == "4.0" }
    }

    @Test func lastConnectionAttemptIsScopedToTheSessionAndConnectionSettings() async throws {
        var share = makeShare()
        let (controller, system, store) = fixture(share)
        system.failures["primary"] = .system(EACCES)
        await controller.connect(share.id)
        #expect(controller.lastConnectionAttempt(for: share.id)?.error != nil)

        let restarted = ShareController(store: store, system: system)
        #expect(restarted.lastConnectionAttempt(for: share.id) == nil)
        share.name = "Renamed"
        try controller.save(share)
        #expect(controller.lastConnectionAttempt(for: share.id)?.error != nil)

        share.host = "new-primary"
        try controller.save(share)
        #expect(controller.lastConnectionAttempt(for: share.id) == nil)
    }

    @Test func automaticRetryIsThrottledAfterFailure() async throws {
        let share = makeShare(auto: true)
        let now = Clock()
        let (controller, system, _) = fixture(share, now: { now.date })
        system.failures["primary"] = .system(EACCES)
        controller.refresh()
        try await waitUntil { controller.lastError(for: share.id) != nil }
        system.failures = [:]
        controller.refresh()
        await Task.yield()
        #expect(system.attempts.count == 1)
        now.date = now.date.addingTimeInterval(31)
        controller.refresh()
        try await waitUntil { controller.volumePath(for: share.id) != nil }
        #expect(system.attempts.count == 2)
    }

    @Test func unconfirmedMountCancellationBlocksRetriesUntilTheVolumeAppears() async {
        let share = makeShare()
        let (controller, system, _) = fixture(share)
        system.failures["primary"] = .system(EINPROGRESS)
        await controller.connect(share.id)
        #expect(!controller.canConnect(share.id))

        system.failures = [:]
        await controller.connect(share.id)
        #expect(system.attempts.map(\.endpoint.host) == ["primary"])

        let arrived = MountedShare(path: "/Volumes/Late", source: "primary:/export")
        system.volumes = [arrived]
        controller.refresh()
        #expect(controller.canConnect(share.id))
        #expect(controller.statuses[share.id] == .mounted(arrived.path))
        #expect(controller.lastError(for: share.id) == nil)
    }

    @Test func repeatedRequestsCannotOverlapAndOtherSharesStillWork() async throws {
        let share = makeShare(auto: true)
        let other = Share(name: "Office", host: "other", exportPath: "/shared")
        let (controller, system, _) = fixture(share, other)
        system.delayedHosts.insert("primary")
        controller.refresh()
        try await waitUntil { system.pending["primary"] != nil }
        let finder = Task { await controller.connectForFinder(share.id) }
        controller.refresh()
        await controller.connect(share.id)
        await controller.disconnect(share.id)
        await controller.connect(other.id)
        #expect(system.attempts.map(\.endpoint.host) == ["primary", "other"])
        #expect(system.attempts.first?.interactive == false)
        #expect(controller.volumePath(for: other.id) == "/Volumes/other")
        system.pending.removeValue(forKey: "primary")?.resume()
        #expect(await finder.value == "/Volumes/primary")
        #expect(controller.volumePath(for: share.id) == "/Volumes/primary")
        #expect(system.unmounts.isEmpty)
    }

    @Test func busyUnmountKeepsMountedStateAndDoesNotPause() async {
        let share = makeShare(auto: true)
        let (controller, system, store) = fixture(share)
        await controller.connect(share.id)
        system.unmountFailure = .system(EBUSY)
        let error = await controller.disconnect(share.id)
        #expect(controller.statuses[share.id] == .mounted("/Volumes/primary"))
        #expect(controller.lastError(for: share.id)?.contains("in use") == true)
        #expect(error?.contains("Finder windows") == true)
        #expect(system.unmountForces == [false])
        #expect(controller.forceDisconnectCandidate(for: share.id) == system.volumes.first)
        #expect(!store.value.paused.contains(share.id))
    }

    @Test func confirmedForceDisconnectUsesTheSelectedVolumeAndPausesAutoConnect() async throws {
        let share = makeShare(auto: true)
        let (controller, system, store) = fixture(share)
        await controller.connect(share.id)
        system.unmountFailure = .system(EBUSY)
        await controller.disconnect(share.id)
        let target = try #require(controller.forceDisconnectCandidate(for: share.id))
        system.unmountFailure = nil

        let error = await controller.disconnect(share.id, forceIfMatching: target)
        #expect(error == nil)
        #expect(system.unmountForces == [false, true])
        #expect(system.unmounts == [target, target])
        #expect(store.value.paused.contains(share.id))
        #expect(controller.statuses[share.id] == .paused)
    }

    @Test func confirmationForAnOldVolumeCannotForceDisconnectItsReplacement() async throws {
        let share = makeShare()
        let (controller, system, _) = fixture(share)
        await controller.connect(share.id)
        let original = try #require(system.volumes.first)
        let replacement = MountedShare(path: "/Volumes/Replacement", source: original.source)
        system.volumes = [replacement]

        let error = await controller.disconnect(share.id, forceIfMatching: original)
        #expect(error == MountError.volumeChanged.localizedDescription)
        #expect(system.unmounts.isEmpty)
        #expect(controller.volumePath(for: share.id) == replacement.path)
    }

    @Test func existingNativeVolumeIsAdoptedWithoutRemounting() async {
        let share = makeShare(auto: true)
        let system = SystemDouble()
        system.volumes = [.init(path: "/Volumes/Existing", source: "nfs://backup/export")]
        let controller = ShareController(store: MemoryStore([share]), system: system)
        let path = await controller.connectForFinder(share.id)
        #expect(path == "/Volumes/Existing")
        #expect(controller.volumePath(for: share.id) == "/Volumes/Existing")
        #expect(controller.connectionDetails(for: share.id)?.addressRole == .backup)
        #expect(controller.lastConnectionAttempt(for: share.id) == nil)
        #expect(system.attempts.isEmpty)
    }

    @Test func duplicatesAndConnectedEditsAreRejected() async throws {
        let share = makeShare()
        let (controller, _, _) = fixture(share)
        let duplicate = Share(name: "Other", host: "BACKUP", exportPath: "/export")
        #expect(throws: ShareError.duplicate) { try controller.save(duplicate) }
        await controller.connect(share.id)
        var edited = share
        edited.host = "elsewhere"
        #expect(throws: ShareError.connected) { try controller.save(edited) }
        #expect(throws: ShareError.connected) { try controller.remove(share.id) }
        edited = share
        edited.name = "Renamed"
        try controller.save(edited)
        #expect(controller.settings.shares.first?.name == "Renamed")
    }

    @Test func failedWriteDoesNotExposeUnsavedEdit() {
        let share = makeShare()
        let (controller, _, store) = fixture(share)
        store.saveError = CocoaError(.fileWriteNoPermission)
        var edited = share
        edited.name = "Renamed"
        #expect(throws: CocoaError.self) { try controller.save(edited) }
        #expect(controller.settings.shares == [share])
    }

    private func makeShare(auto: Bool = false) -> Share {
        Share(name: "Media", host: "primary", backupHost: "backup", exportPath: "/export", autoConnect: auto)
    }

    private func fixture(_ shares: Share..., now: @escaping () -> Date = Date.init)
        -> (ShareController, SystemDouble, MemoryStore) {
        let store = MemoryStore(shares)
        let system = SystemDouble()
        return (ShareController(store: store, system: system, now: now), system, store)
    }

    private func waitUntil(_ predicate: @MainActor () -> Bool) async throws {
        for _ in 0..<100 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(predicate(), "The asynchronous operation did not finish")
    }
}

private final class Clock {
    var date = Date(timeIntervalSince1970: 100)
}

@MainActor
private final class MemoryStore: ShareStore {
    var value = ShareSettings()
    var saveError: CocoaError?

    init(_ shares: [Share]) { value.shares = shares }
    func load() -> ShareSettings { value }

    func save(_ settings: ShareSettings) throws {
        if let saveError { throw saveError }
        value = settings
    }
}

@MainActor
private final class SystemDouble: MountSystem {
    struct Attempt {
        let endpoint: Endpoint
        let version: NFSVersion
        let readOnly: Bool
        let interactive: Bool
        let localLocks: Bool
        let normalizeNames: Bool
    }

    var volumes: [MountedShare] = []
    var attempts: [Attempt] = []
    var testAttempts: [Attempt] = []
    var testInfo: NFSMountInfo?
    var unmounts: [MountedShare] = []
    var unmountForces: [Bool] = []
    var failures: [String: MountError] = [:]
    var unreachableHosts: Set<String> = []
    var mountReport: [MountedShare: NFSMountInfo] = [:]
    var delayMountReport = false
    var pendingMountReport: CheckedContinuation<[MountedShare: NFSMountInfo]?, Never>?
    var mountSources: [String: String] = [:]
    var missingMountHosts: Set<String> = []
    var delayedHosts: Set<String> = []
    var pending: [String: CheckedContinuation<Void, Never>] = [:]
    var unmountFailure: MountError?

    func mountedShares() -> [MountedShare] { volumes }
    func mountInfo() async -> [MountedShare: NFSMountInfo]? {
        if delayMountReport {
            return await withCheckedContinuation { pendingMountReport = $0 }
        }
        return mountReport
    }

    func completeMountReport(_ report: [MountedShare: NFSMountInfo]?) {
        let pending = pendingMountReport
        pendingMountReport = nil
        pending?.resume(returning: report)
    }

    func mount(_ endpoint: Endpoint, version: NFSVersion, readOnly: Bool, interactive: Bool,
               localLocks: Bool, normalizeNames: Bool) async throws -> [String] {
        attempts.append(.init(endpoint: endpoint, version: version, readOnly: readOnly,
                              interactive: interactive, localLocks: localLocks, normalizeNames: normalizeNames))
        if delayedHosts.contains(endpoint.host) {
            await withCheckedContinuation { pending[endpoint.host] = $0 }
        }
        if let failure = failures[endpoint.host] { throw failure }
        let path = "/Volumes/\(endpoint.host)"
        if missingMountHosts.contains(endpoint.host) { return [path] }
        let source = mountSources[endpoint.host] ?? "\(endpoint.host):\(endpoint.path)"
        volumes.append(.init(path: path, source: source))
        return [path]
    }

    func unmount(_ volume: MountedShare, force: Bool) async throws {
        unmounts.append(volume)
        unmountForces.append(force)
        if let unmountFailure { throw unmountFailure }
        volumes.removeAll { $0 == volume }
    }

    func testMount(_ endpoint: Endpoint, version: NFSVersion, localLocks: Bool,
                   normalizeNames: Bool) async throws -> NFSMountInfo? {
        testAttempts.append(.init(endpoint: endpoint, version: version, readOnly: true,
                                  interactive: false, localLocks: localLocks, normalizeNames: normalizeNames))
        if delayedHosts.contains(endpoint.host) {
            await withCheckedContinuation { pending[endpoint.host] = $0 }
        }
        if let failure = failures[endpoint.host] { throw failure }
        return testInfo
    }

    func isReachable(_ endpoint: Endpoint) async -> Bool { !unreachableHosts.contains(endpoint.host) }
}

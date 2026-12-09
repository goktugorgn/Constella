import Foundation
import Testing
@testable import ConstellaCore

private let environment = ProcessInfo.processInfo.environment

@MainActor
struct LiveNFSTests {
    @Test(.enabled(if: environment["CONSTELLA_TEST_NFS_HOST"] != nil &&
                    environment["CONSTELLA_TEST_NFS_EXPORT"] != nil,
                   "Set CONSTELLA_TEST_NFS_HOST and CONSTELLA_TEST_NFS_EXPORT to a disposable export."))
    func mountAndUnmountReadOnlyExport() async throws {
        let host = try #require(environment["CONSTELLA_TEST_NFS_HOST"])
        let path = try #require(environment["CONSTELLA_TEST_NFS_EXPORT"])
        let version = environment["CONSTELLA_TEST_NFS_VERSION"]
        let share = try Share(name: "Live test", host: host, exportPath: path,
                             version: version.flatMap(NFSVersion.init(rawValue:)) ?? .automatic,
                             readOnly: true, localLocks: environment["CONSTELLA_TEST_NFS_LOCAL_LOCKS"] == "1")
            .validated()
        let endpoint = try #require(share.endpoints.first)
        let system = MacMountSystem()
        let before = try system.mountedShares()
        try #require(!before.contains { $0.endpoint == endpoint }, "Use an export that is not mounted.")
        let returned = try await system.mount(endpoint, version: share.version, readOnly: true,
                                              interactive: false, localLocks: share.usesLocalLocks)
        let mounted = try #require(system.mountedShares().first {
            !before.contains($0) && (returned.contains($0.path) || $0.endpoint == endpoint)
        })
        let testMountsBefore = try MacMountSystem.snapshot().filter { $0.path.hasPrefix(MacMountSystem.testMountPrefix) }
        do {
            let details = try await system.testMount(endpoint, version: share.version, localLocks: share.usesLocalLocks)
            #expect(details?.isUnresponsive == false)
            #expect(details?.version != nil)
            #expect(try system.mountedShares().contains(mounted))
            let testMountsAfter = try MacMountSystem.snapshot().filter { $0.path.hasPrefix(MacMountSystem.testMountPrefix) }
            #expect(Set(testMountsAfter) == Set(testMountsBefore))
        } catch {
            try await system.unmount(mounted)
            throw error
        }
        try await system.unmount(mounted)
        #expect(try !system.mountedShares().contains(mounted))
    }
}

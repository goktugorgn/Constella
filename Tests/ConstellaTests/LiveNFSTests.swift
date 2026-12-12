import Foundation
import Testing
@testable import ConstellaCore

private let environment = ProcessInfo.processInfo.environment

@MainActor
@Suite(.serialized)
struct LiveNFSTests {
    @Test(.enabled(if: environment["CONSTELLA_TEST_SMB_HOST"] != nil &&
                    environment["CONSTELLA_TEST_SMB_SHARE"] != nil,
                   "Set CONSTELLA_TEST_SMB_HOST and CONSTELLA_TEST_SMB_SHARE to a disposable share."))
    func testsReadOnlySMBShareAndCleansUp() async throws {
        let share = try Share(name: "SMB test", host: try #require(environment["CONSTELLA_TEST_SMB_HOST"]),
                              exportPath: try #require(environment["CONSTELLA_TEST_SMB_SHARE"]),
                              fileProtocol: .smb, smbUser: environment["CONSTELLA_TEST_SMB_USER"]).validated()
        let endpoint = try #require(share.endpoints.first)
        let before = Set(try MacMountSystem.snapshot())
        try #require(!before.contains { $0.endpoint?.matches(endpoint) == true }, "Use an unmounted test share.")
        let info = try await MacMountSystem().testMount(
            endpoint, version: .automatic, localLocks: false, smbUser: share.smbUser,
            forceSMBSignIn: environment["CONSTELLA_TEST_SMB_FORCE_SIGN_IN"] == "1"
        )
        #expect(info?.version != nil)
        let after = Set(try MacMountSystem.snapshot())
        #expect(!after.subtracting(before).contains { $0.path.hasPrefix(MacMountSystem.testMountPrefix) })
    }

    @Test func failedLocalNetFSTestRemovesItsTemporaryMountPoint() async throws {
        let prefix = MacMountSystem.testMountPrefix
        let parent = URL(filePath: prefix).deletingLastPathComponent()
        let basename = URL(filePath: prefix).lastPathComponent
        func testDirectories() throws -> Set<String> {
            Set(try FileManager.default.contentsOfDirectory(atPath: parent.path).filter { $0.hasPrefix(basename) })
        }
        let before = try testDirectories()
        // A unique export name avoids reusing any localhost mount or contacting a NAS.
        let endpoint = Endpoint(host: "127.0.0.1", path: "/constella-ci-\(UUID().uuidString)")
        do {
            _ = try await MacMountSystem().testMount(endpoint, version: .v3, localLocks: false)
            Issue.record("An unconfigured loopback export unexpectedly mounted")
        } catch let error as MountError {
            if case .system = error {
                // A missing NFS service and local-network denial are both valid here.
            } else {
                Issue.record(error)
            }
        }
        #expect(try testDirectories() == before)
    }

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

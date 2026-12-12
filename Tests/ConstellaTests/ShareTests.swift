import Foundation
import Testing
@testable import ConstellaCore

struct ShareTests {
    @Test func normalizesAddressesAndEncodesURL() throws {
        let share = try Share(name: " Work ", host: " NAS.EXAMPLE. ",
                              backupHost: "[2001:0db8::1]", exportPath: "/media/C# Clips?").validated()
        #expect(share.name == "Work")
        #expect(share.host == "nas.example")
        #expect(share.backupHost == "2001:db8::1")
        let url = try share.endpoints[1].url(version: .automatic)
        #expect(url.absoluteString == "nfs://[2001:db8::1]/media/C%23%20Clips%3F?options=vers:4.1-3")
    }

    @Test(arguments: ["nfs://nas", "bad host", "nas:2049", "-nas", "nas..example", ""])
    func rejectsInvalidAddress(_ host: String) {
        #expect(throws: ShareError.self) {
            try Share(name: "Work", host: host, exportPath: "/work").validated()
        }
    }

    @Test(arguments: ["home", "/x/../home", "/x/./home", "/x\n/home"])
    func rejectsInvalidExport(_ path: String) {
        #expect(throws: ShareError.self) {
            try Share(name: "Work", host: "nas", exportPath: path).validated()
        }
    }

    @Test func acceptsRootAndPreservesSpaces() throws {
        #expect(try Share(name: "Root", host: "nas", exportPath: "/").validated().exportPath == "/")
        #expect(try Share(name: "Root", host: "nas", exportPath: "/x//space /").validated().exportPath == "/x/space ")
    }

    @Test func recognizesNativeMountSources() {
        let endpoint = Endpoint(host: "nas.example", path: "/vol/shared data")
        #expect(Endpoint(mountedFrom: "NAS.example.:/vol/shared data") == endpoint)
        #expect(Endpoint(mountedFrom: "nfs://nas.example/vol/shared%20data?options=vers:4.1") == endpoint)
        #expect(Endpoint(mountedFrom: "[2001:db8::1]:/") == Endpoint(host: "2001:db8::1", path: "/"))
        #expect(Endpoint(mountedFrom: "2001:db8::1:/") == Endpoint(host: "2001:db8::1", path: "/"))
        #expect(Endpoint(mountedFrom: "/dev/disk1s1") == nil)
    }

    @Test func localLockingRequiresExplicitNFS3() throws {
        let endpoint = Endpoint(host: "nas", path: "/export")
        #expect(try endpoint.url(version: .v3).absoluteString == "nfs://nas/export?options=vers:3")
        #expect(try endpoint.url(version: .v3, localLocks: true).absoluteString ==
                "nfs://nas/export?options=vers:3,locallocks")
        #expect(try endpoint.url(version: .automatic, localLocks: true).absoluteString ==
                "nfs://nas/export?options=vers:4.1-3")
        var share = Share(name: "Media", host: "nas", exportPath: "/export", version: .v3, localLocks: true)
        #expect(try share.validated().usesLocalLocks)
        share.version = .v41
        #expect(try share.validated().localLocks == nil)
    }

    @Test(arguments: NFSVersion.allCases)
    func requestsNameNormalizationOnlyWhenEnabled(_ version: NFSVersion) throws {
        let endpoint = Endpoint(host: "nas", path: "/export")
        let options = version == .v3 ? "vers:3,locallocks" : "vers:\(version.mountOption)"
        #expect(try endpoint.url(version: version, localLocks: true).query == "options=\(options)")
        #expect(try endpoint.url(version: version, localLocks: true, normalizeNames: true).query ==
                "options=\(options),nfc")
    }
}

@MainActor
struct ShareStoreTests {
    @Test func loadsLegacySettingsWithoutNewMountOptions() throws {
        let directory = URL.temporaryDirectory.appending(path: "ConstellaTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = JSONShareStore(url: directory.appending(path: "Shares.json"))
        let legacy = """
        {
          "shares": [{
            "id": "B3F17E91-18B3-4531-9D16-3A57C5685BAD",
            "name": "Legacy share",
            "host": "nas.example.net",
            "backupHost": "",
            "exportPath": "/work",
            "version": "v3",
            "readOnly": true,
            "autoConnect": true
          }],
          "paused": ["B3F17E91-18B3-4531-9D16-3A57C5685BAD"]
        }
        """
        try Data(legacy.utf8).write(to: store.url)

        let settings = try store.load()
        let share = try #require(settings.shares.first)
        #expect(share.version == .v3)
        #expect(share.connectionProtocol == .nfs)
        #expect(settings.shares(for: .nfs) == [share])
        #expect(settings.shares(for: .smb).isEmpty)
        #expect(share.localLocks == nil)
        #expect(!share.usesLocalLocks)
        #expect(!share.usesNameNormalization)
        #expect(settings.paused == [share.id])
    }

    @Test func controllerDoesNotOverwriteUnreadableSettings() throws {
        let directory = URL.temporaryDirectory.appending(path: "ConstellaTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = JSONShareStore(url: directory.appending(path: "Shares.json"))
        let broken = Data(#"{"shares":["#.utf8)
        try broken.write(to: store.url)
        let controller = ShareController(store: store, system: MacMountSystem())
        #expect(controller.storageError != nil)

        let draft = Share(name: "Work", host: "nas.example.net", exportPath: "/work")
        #expect(throws: CocoaError.self) { try controller.save(draft) }
        #expect(controller.settings.shares.isEmpty)
        #expect(try Data(contentsOf: store.url) == broken)
    }

    @Test func settingsRoundTripIncludingManualDisconnect() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ConstellaTests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = JSONShareStore(url: folder.appending(path: "Shares.json"))
        #expect(try store.load() == ShareSettings())
        let share = Share(name: "Work", host: "files", backupHost: "files-vpn", exportPath: "/",
                          version: .v41, readOnly: true, autoConnect: true)
        var settings = ShareSettings()
        settings.shares = [share]
        settings.paused = [share.id]
        try store.save(settings)
        #expect(try store.load() == settings)
        #expect(try store.load().shares.first?.localLocks == nil)
        settings.shares[0].version = .v3
        settings.shares[0].localLocks = true
        settings.shares[0].normalizeNames = true
        try store.save(settings)
        #expect(try store.load() == settings)
        try Data("broken".utf8).write(to: store.url)
        #expect(throws: DecodingError.self) { try store.load() }
    }

    @Test func macOSCanReadTheMountTableWithoutRemoteIO() throws {
        _ = try MacMountSystem().mountedShares()
    }
}

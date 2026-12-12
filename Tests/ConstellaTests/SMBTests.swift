import Foundation
import Testing
@testable import ConstellaCore

struct SMBTests {
    @Test func browseURLDoesNotSpecifyAShareOrPassword() throws {
        let endpoint = Endpoint(host: "nas.example.net", path: "", fileProtocol: .smb)
        let url = try endpoint.url(version: .automatic, smbUser: "user@example.net")
        #expect(url.absoluteString == "smb://user%40example.net@nas.example.net")
        #expect(url.path.isEmpty && url.password == nil)
    }
    @Test func smbURLsEscapeUserAndShareWithoutNFSOptions() throws {
        let share = try Share(name: "NAS", host: "[2001:db8::1]", exportPath: "Eğitim #1",
                              version: .v3, localLocks: true, normalizeNames: true,
                              fileProtocol: .smb, smbUser: "user@example.net").validated()
        let endpoint = try #require(share.endpoints.first)
        let url = try endpoint.url(version: share.version, smbUser: share.smbUser)
        #expect(url.absoluteString == "smb://user%40example.net@[2001:db8::1]/E%C4%9Fitim%20%231")
        #expect(!share.usesLocalLocks && !share.usesNameNormalization)
        #expect(share.version == .automatic)
        let settings = try JSONDecoder().decode(Share.self, from: JSONEncoder().encode(share))
        #expect(settings == share)
    }

    @Test(arguments: ["", ".", "..", "smb://nas/share", "/volume/share", "parent/child", "a\\b"])
    func rejectsInvalidSMBShareNames(_ name: String) {
        #expect(throws: ShareError.invalidSMBShare) {
            try Share(name: "NAS", host: "nas", exportPath: name, fileProtocol: .smb).validated()
        }
    }

    @Test func smbMountSourceMatchesCaseInsensitivelyAndKeepsProtocolDistinct() throws {
        let mounted = try #require(Endpoint(mountedFrom: "//DOMAIN;user@NAS.local/E%C4%9FITIM%20%231",
                                             fileProtocol: .smb))
        let configured = Endpoint(host: "nas.local", path: "EĞITIM #1", fileProtocol: .smb)
        #expect(mounted.matches(configured))
        #expect(!mounted.matches(.init(host: "nas.local", path: configured.path)))
        #expect(Endpoint(mountedFrom: "//nas/Media/Subfolder", fileProtocol: .smb) == nil)
    }

    @Test(arguments: ["account:password", "account\nname"])
    func rejectsPasswordSyntaxAndControlCharactersInPreferredAccount(_ user: String) {
        #expect(throws: ShareError.invalidSMBUser) {
            try Share(name: "NAS", host: "nas", exportPath: "Media",
                      fileProtocol: .smb, smbUser: user).validated()
        }
    }

    @Test func negotiatedSMBVersionIsReadOnlyFromTheSelectedMountReport() {
        let data = Data(#"[{"share_name":"Media","SMB_VERSION":"SMB_3.1.1"}]"#.utf8)
        #expect(SMBMountInfo.decode(data)?.version == "3.1.1")
        #expect(SMBMountInfo.decode(Data(#"[{"SMB_VERSION":"SMB_2.002"}]"#.utf8))?.version == "2.0.2")
        #expect(SMBMountInfo.decode(Data(#"[{"SMB_NEGOTIATE":["SMBV_NEG_SMB3_ENABLED"]}]"#.utf8)) == nil)
        #expect(SMBMountInfo.decode(Data(#"[{"SMB_VERSION":"SMB_3.1.1"},{"SMB_VERSION":"SMB_2.1"}]"#.utf8)) == nil)
    }
}

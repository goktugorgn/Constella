import Foundation
import Testing
@testable import ConstellaCore

struct NFSMountHealthTests {
    @Test func decodesTheHealthAndNegotiatedVersionFromNFSStat() throws {
        let report = """
        {
          "nas:/archive": {
            "Mount Point": "/Volumes/My Archive",
            "Original mount options": {"NFS parameters":["vers=3-4.1"]},
            "Current mount parameters": {"NFS parameters":["vers=4.1","tcp"]},
            "Status flags": {"Bitmask":"0x2","Flags":["not responding"]}
          },
          "nas:/old": {
            "Mount Point": "/Volumes/Old",
            "Current mount parameters": {"NFS parameters":["vers=3"]},
            "Status flags": {"Bitmask":"0x1","Flags":["dead"]}
          },
          "nas:/backup": {
            "Mount Point": "/Volumes/Backup",
            "Original mount options": {"NFS parameters":["vers=4.0"]},
            "Current mount parameters": {"NFS parameters":["vers=3-4.1"]}
          }
        }
        """
        let result = try #require(NFSMountHealth.decode(Data(report.utf8)))
        #expect(result == [
            MountedShare(path: "/Volumes/My Archive", source: "nas:/archive"):
                NetworkMountInfo(isUnresponsive: true, version: "4.1", transport: "TCP"),
            MountedShare(path: "/Volumes/Old", source: "nas:/old"):
                NetworkMountInfo(isUnresponsive: true, version: "3"),
            MountedShare(path: "/Volumes/Backup", source: "nas:/backup"):
                NetworkMountInfo(isUnresponsive: false)
        ])
    }

    @Test func distinguishesAnUnavailableReportFromAHealthyReport() {
        #expect(NFSMountHealth.decode(Data("Invalid response".utf8)) == nil)
        #expect(NFSMountHealth.decode(Data("{}".utf8)) == [:])
    }

    @Test(arguments: ["null", "{}", #"{"NFS parameters":"vers=4.0"}"#,
                      #"{"NFS parameters":["tcp","vers="]}"#])
    func missingOrMalformedCurrentParametersPreserveMountHealth(_ parameters: String) throws {
        let report = """
        {
          "nas:/export": {
            "Mount Point": "/Volumes/Media",
            "Original mount options": {"NFS parameters":["vers=4.0"]},
            "Current mount parameters": \(parameters),
            "Status flags": {"Flags":["not responding"]}
          }
        }
        """
        let volume = MountedShare(path: "/Volumes/Media", source: "nas:/export")
        let result = try #require(NFSMountHealth.decode(Data(report.utf8)))
        #expect(result[volume]?.isUnresponsive == true)
        #expect(result[volume]?.version == nil)
    }
}

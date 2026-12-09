import Foundation
import Testing
@testable import ConstellaCore

struct NFSMountHealthTests {
    @Test func decodesTheUnresponsiveAndDeadVolumesFromNFSStat() throws {
        let report = """
        {
          "nas:/archive": {
            "Mount Point": "/Volumes/My Archive",
            "Status flags": {"Bitmask":"0x2","Flags":["not responding"]}
          },
          "nas:/old": {
            "Mount Point": "/Volumes/Old",
            "Status flags": {"Bitmask":"0x1","Flags":["dead"]}
          },
          "nas:/backup": {
            "Mount Point": "/Volumes/Backup"
          }
        }
        """
        let result = try #require(NFSMountHealth.decode(Data(report.utf8)))
        #expect(result == [
            MountedShare(path: "/Volumes/My Archive", source: "nas:/archive"),
            MountedShare(path: "/Volumes/Old", source: "nas:/old")
        ])
    }

    @Test func distinguishesAnUnavailableReportFromAHealthyReport() {
        #expect(NFSMountHealth.decode(Data("Invalid response".utf8)) == nil)
        #expect(NFSMountHealth.decode(Data("{}".utf8)) == [])
    }
}

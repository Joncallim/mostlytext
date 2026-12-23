@testable import FileTree
import Foundation
import Testing

@Suite("Installation sidebar records retain their original keys")
struct FileTreeInstallationAdmissionTests {
    @Test func filterRejectsDistinctNamesThatCompareEqual() {
        let raw = Data(#"{"showsHiddenFiles":false,"supportedFilesOnly":false,"foldersFirst":true,"é":1,"e\u0301":2}"#
            .utf8)
        #expect(!FileTreeInstallationAdmission.admits(["fileTree.filter": raw]))
    }

    @Test func recentRecordsRejectDistinctNamesThatCompareEqual() {
        let raw = Data(#"{"bookmark":"AQ==","lexicalURL":"file:///tmp/x","é":1,"e\u0301":2}"#.utf8)
        for key in ["fileTree.recentRoots", "fileTree.recentFiles"] {
            #expect(!FileTreeInstallationAdmission.admits([key: [raw]]))
        }
    }

    @Test func structuredBookmarksMustRoundTripInTheirOwnStore() {
        let document = Data(#"{"bookmark":"AQ==","lexicalURL":"file:///tmp/x","fingerprint":{"inode":7}}"#.utf8)
        let future = Data(#"{"bookmark":"AQ==","lexicalURL":"file:///tmp/x","fingerprint":[1]}"#.utf8)
        let invalid = Data(#"{"bookmark":"!","lexicalURL":"file:///tmp/x"}"#.utf8)
        #expect(FileTreeInstallationAdmission.admits(["fileTree.recentFiles": [document]]))
        #expect(!FileTreeInstallationAdmission.admits(["fileTree.recentRoots": [document]]))
        for key in ["fileTree.recentRoots", "fileTree.recentFiles"] {
            #expect(!FileTreeInstallationAdmission.admits([key: [invalid]]))
            #expect(!FileTreeInstallationAdmission.admits([key: [future]]))
        }
    }

    @Test func onlyOpaqueLegacyRecordsBypassStructuralChecks() {
        let valid = Data(#"{"bookmark":"AQ==","lexicalURL":"file:///tmp/x"}"#.utf8)
        let duplicate = Data(#"{"bookmark":"AQ==","bookmark":"Ag==","lexicalURL":"file:///tmp/x"}"#.utf8)
        let partial = Data(" \r\n\t{\"bookmark\":".utf8)
        let future = Data(#"{"bookmark":"AQ==","lexicalURL":"file:///tmp/x","future":true}"#.utf8)
        let list = Data(#"[{"bookmark":"AQ=="}]"#.utf8)
        let opaque = Data([255, 0, 1])
        for key in ["fileTree.recentRoots", "fileTree.recentFiles"] {
            #expect(FileTreeInstallationAdmission.admits([key: [opaque, valid]]))
            for data in [duplicate, partial, future, list] {
                #expect(!FileTreeInstallationAdmission.admits([key: [opaque, valid, data]]))
            }
        }
    }
}

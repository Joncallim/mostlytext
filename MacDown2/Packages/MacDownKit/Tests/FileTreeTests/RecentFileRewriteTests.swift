import FileCore
@testable import FileTree
import Foundation
import Testing

extension RecentFileDocumentsTests {
    @Test(arguments: [true, false])
    func replacementDoesNotAdoptAnUnrelatedFile(late: Bool) throws {
        let file = try TempFile(name: "chosen.md")
        let prefs = try makePreferences()
        let recents = RecentFileDocuments(preferences: prefs, preservesUnavailableBookmarks: true)
        let files = FileStore()
        recents.record(file.url)
        let other = file.url.deletingLastPathComponent().appendingPathComponent("moved.md")
        func changeOwner() throws {
            try FileManager.default.moveItem(at: file.url, to: other)
            try Data("foreign".utf8).write(to: file.url)
        }
        if !late {
            try changeOwner()
        }
        let before = try files.readRevision(from: file.url)
        let after = try files.write("published", to: file.url, expectedRevision: before)
        try #require(before.fileObjectID != after.fileObjectID)
        if late {
            try changeOwner()
        }
        try recents.noteWrite(#require(FileRewrite(prior: before, published: after)))
        let now = try files.readRevision(from: file.url)
        let reloaded = RecentFileDocuments(preferences: prefs, preservesUnavailableBookmarks: true)
        for store in [recents, reloaded] {
            #expect(store.resolve(file.url)?.fileObjectID != now.fileObjectID)
        }
        #expect(try String(contentsOf: file.url, encoding: .utf8) == (late ? "foreign" : "published"))
    }
}

extension RecentFileDocumentsTests {
    @Test func savedAliasFollowsConsecutivePublicationsAcrossLaunches() throws {
        let file = try TempFile(name: "source.md")
        let alias = file.url.deletingLastPathComponent().appendingPathComponent("alias.md")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: file.url)
        let prefs = try makePreferences()
        let files = FileStore()
        var old = try files.readRevision(from: file.url)
        RecentFileDocuments(preferences: prefs).record(alias, loaded: old)
        let recents = RecentFileDocuments(preferences: prefs)
        for body in ["second", "third"] {
            let published = try files.write(body, to: file.url, expectedRevision: old)
            let receipt = try #require(FileRewrite(prior: old, published: published))
            recents.noteWrite(receipt)
            #expect(recents.resolve(alias)?.fileObjectID == published.fileObjectID)
            #expect(recents.documents == [alias.standardizedFileURL])
            old = published
        }
        let relaunched = RecentFileDocuments(preferences: prefs)
        #expect(relaunched.resolve(alias)?.fileObjectID == old.fileObjectID)
    }
}

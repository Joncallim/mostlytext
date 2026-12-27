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

extension RecentFileDocumentsTests {
    @Test(arguments: [false, true], [false, true])
    func delayedReceiptsForConsecutiveChangesMustReachTheLastFile(reversed: Bool, alias: Bool) throws {
        let file = try TempFile(name: "queued.md")
        let sibling = try TempFile()
        let folder = sibling.url.deletingLastPathComponent().appendingPathComponent("alias", isDirectory: true)
        let url = alias ? folder.appendingPathComponent("queued.md") : file.url
        if alias {
            let parent = file.url.deletingLastPathComponent()
            try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: parent)
        }
        let prefs = try makePreferences()
        let files = FileStore()
        let recents = RecentFileDocuments(preferences: prefs)
        let before = try files.readRevision(from: url)
        recents.record(url, loaded: before)
        let middle = try files.write("second", to: url, expectedRevision: before)
        let last = try files.write("third", to: url, expectedRevision: middle)
        let first = try #require(FileRewrite(prior: before, published: middle))
        let second = try #require(FileRewrite(prior: middle, published: last))
        recents.noteWrite(reversed ? second : first)
        // The missing receipt is needed to establish continuity.
        let cold = RecentFileDocuments(preferences: prefs, preservesUnavailableBookmarks: true)
        #expect(cold.resolve(url) == nil)
        recents.noteWrite(reversed ? first : second)
        #expect(recents.resolve(url)?.fileObjectID == last.fileObjectID)
        let loaded = RecentFileDocuments(preferences: prefs)
        #expect(loaded.resolve(url)?.fileObjectID == last.fileObjectID)
        #expect(loaded.documents == [url.standardizedFileURL])
    }
}

extension RecentFileDocumentsTests {
    @Test(arguments: [false, true])
    func identicalBytesDoNotConnectUnrelatedWriteReceipts(reversed: Bool) throws {
        let file = try TempFile(name: "queued.md")
        let prefs = try makePreferences()
        let files = FileStore()
        let recents = RecentFileDocuments(preferences: prefs, preservesUnavailableBookmarks: true)
        let before = try files.readRevision(from: file.url)
        recents.record(file.url, loaded: before)
        let ours = try files.write("same", to: file.url, expectedRevision: before)
        let retained = file.url.deletingLastPathComponent().appendingPathComponent("ours.md")
        try FileManager.default.moveItem(at: file.url, to: retained)
        try Data("same".utf8).write(to: file.url)
        let other = try files.readRevision(from: file.url)
        try #require(ours.fileObjectID != other.fileObjectID && ours.sha256 == other.sha256)
        let last = try files.write("third", to: file.url, expectedRevision: other)
        let first = try #require(FileRewrite(prior: before, published: ours))
        let second = try #require(FileRewrite(prior: other, published: last))
        recents.noteWrite(reversed ? second : first)
        recents.noteWrite(reversed ? first : second)
        let reloaded = RecentFileDocuments(preferences: prefs, preservesUnavailableBookmarks: true)
        for store in [recents, reloaded] {
            #expect(store.resolve(file.url)?.fileObjectID != last.fileObjectID)
        }
        #expect(try Data(contentsOf: retained) == Data("same".utf8))
        #expect(try Data(contentsOf: file.url) == Data("third".utf8))
    }
}

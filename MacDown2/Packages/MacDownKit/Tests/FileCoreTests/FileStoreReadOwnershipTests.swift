@testable import FileCore
import Foundation
import Testing

struct FileStoreReadOwnershipTests {
    @Test func aPathRestoredAfterCopyCannotAttributeDifferentBytesToTheSelectedFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selected.md")
        let saved = directory.appendingPathComponent("original.md")
        let original = Data("chosen".utf8)
        try original.write(to: file)
        let store = FileStore()
        let expected = try store.readRevision(from: file)
        var changed = false
        var restored = false
        let result = try store.readStableBytes(from: file) {
            guard !changed else { return }
            try FileManager.default.moveItem(at: file, to: saved)
            try Data("second".utf8).write(to: file)
            changed = true
        } afterCopy: {
            guard !restored else { return }
            try FileManager.default.removeItem(at: file)
            try FileManager.default.moveItem(at: saved, to: file)
            restored = true
        }
        #expect(changed && restored)
        #expect(result.data == original)
        #expect(result.revision.fileObjectID == expected.fileObjectID)
        #expect(result.revision.sha256 == expected.sha256)
        #expect(try Data(contentsOf: file) == original)
    }
}

import Darwin
@testable import FileCore
import Foundation
import Testing

struct SnapshotReadErrorTests {
    @Test func failedReadIsDistinctFromEarlyEndOfFile() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let output = open(file.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        try #require(output >= 0)
        defer { Darwin.close(output); try? FileManager.default.removeItem(at: file) }
        let store = FileStore()
        #expect(try store.readContents(of: output, count: 0, cancellable: false).isEmpty)
        #expect(throws: POSIXError(.EBADF)) {
            _ = try store.readContents(of: output, count: 1, cancellable: false)
        }
        let input = open(file.path, O_RDONLY)
        try #require(input >= 0)
        defer { Darwin.close(input) }
        do {
            _ = try store.readContents(of: input, count: 1, cancellable: false)
            Issue.record("A short read supplied a complete snapshot")
        } catch FileStoreError.fileChangedDuringRead {}
    }
}

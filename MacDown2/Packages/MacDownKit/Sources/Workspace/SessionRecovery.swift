import FileCore
import Foundation

/// A single launch owns both the frozen session and its recovery reads.
/// Resolve all records before retiring any copies or publishing a new
/// session. An I/O error aborts this handoff, while an absent copy is valid.
public struct SessionRecovery: Sendable {
    public let session: WorkspaceSession
    public let buffer: RecoveryBuffer
    let drafts: [String?]

    public init(session: WorkspaceSession, buffer: RecoveryBuffer) async throws {
        self.session = session
        self.buffer = buffer
        var drafts = [String?]()
        for record in session.tabs {
            try await drafts.append(Self.read(record, from: buffer))
        }
        self.drafts = drafts
    }

    static func read(_ record: TabRecord, from buffer: RecoveryBuffer) async throws -> String? {
        guard let id = record.fileURL?.standardizedFileURL.absoluteString ?? record.untitledDocumentID
        else { return nil }
        return try await buffer.load(for: id, epoch: record.documentRecoveryEpoch)
    }
}

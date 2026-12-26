import FileCore
import Foundation

/// A single launch owns both the frozen session and its recovery reads.
/// Resolve all records before retiring any copies or publishing a new
/// session. An I/O error aborts this handoff, while an absent copy is valid.
public struct SessionRecovery: Sendable {
    public let session: WorkspaceSession
    public let buffer: RecoveryBuffer
    let restored: [(record: TabRecord, draft: String?)]

    public init(session: WorkspaceSession, buffer: RecoveryBuffer) async throws {
        self.session = session
        self.buffer = buffer
        var restored: [(TabRecord, String?)] = []
        for record in session.tabs {
            try await restored.append(Self.read(record, from: buffer))
        }
        self.restored = restored
    }

    static func read(
        _ record: TabRecord, from buffer: RecoveryBuffer
    ) async throws -> (record: TabRecord, draft: String?) {
        guard let id = record.fileURL?.standardizedFileURL.absoluteString ?? record.untitledDocumentID
        else { return (record, nil) }
        let saved = try await buffer.sessionDraft(for: id, epoch: record.documentRecoveryEpoch)
        var current = record
        current.documentRecoveryEpoch = saved.epoch
        if let untitledID = saved.untitledID {
            current.fileURL = nil
            current.untitledDocumentID = untitledID
            current.baseSHA256 = nil
        }
        return (current, saved.content)
    }
}

import Foundation

// MARK: - Text mutation

public extension FileDocument {
    /// Returns a new document with `text` updated and the dirty flag set.
    ///
    /// Use this method for **user edits**. Unlike `updatingText`, this method
    /// always transitions a `.clean` document to `.dirty`, even when the new text
    /// is identical to the current text. This matches NSTextView's behavior,
    /// where any editing transaction (including a no-op keystroke) marks the
    /// document as edited.
    func edited(text newText: String) -> FileDocument {
        var copy = self
        copy.text = newText
        copy.unavailableCleanText = nil
        switch copy.state {
        case .clean:
            copy.state = .dirty
        case .dirty, .conflict:
            break
        case .promptingClose:
            // If the user edits while being prompted, return to dirty.
            copy.state = .dirty
        }
        copy.advanceMutation()
        return copy
    }

    /// Only the completed replay of an editor history group can revisit a save
    /// point. Use the same lossless encoding as Save, including the BOM. No
    /// filesystem access or full-document hashing on the ordinary typing path.
    func replayingHistory(text newText: String) -> FileDocument {
        var copy = edited(text: newText)
        guard state == .dirty || state == .clean,
              backingState == .available, pendingExternalRevision == nil,
              let revision = lastKnownRevision, revision.url == fileURL,
              let data = fileStore.encodedData(newText, encoding: encoding.encoding, bom: encoding.bom),
              data.count == revision.fileSize, fileStore.sha256(data) == revision.sha256
        else { return copy }
        copy.state = .clean
        return copy
    }
}

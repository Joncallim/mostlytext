import Foundation
import TextSearch

/// SwiftUI needs one observation for the exact query and the editor action
/// that supplied it. Repeated Command-E on the same phrase is still an
/// explicit choice, even if it interrupted an earlier reveal.
public struct EditorFindQueryUpdate: Equatable, Sendable {
    let phrase: ExactTextFingerprint
    public let selection: NSRange?
    private let selectionRequest: UUID?

    init(_ query: String, selection: NSRange? = nil) {
        phrase = ExactTextFingerprint(query)
        self.selection = selection
        selectionRequest = selection == nil ? nil : UUID()
    }
}

public extension EditorFindModel {
    var currentMatch: SearchMatch? {
        guard let currentIndex, matches.indices.contains(currentIndex) else { return nil }
        return matches[currentIndex]
    }

    var matchCount: Int {
        matches.count
    }
}

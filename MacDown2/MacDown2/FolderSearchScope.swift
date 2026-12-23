import Foundation
import TextSearch

/// Editing only changes this window's next query. The actor receives a copy
/// together with the generation's root and immutable search text.
struct FolderSearchScope: Sendable, Equatable {
    var options = SearchOptions()
    var include = ""
    var exclude = ""
    var includeHidden = false

    var filter: FolderSearchFilter {
        let unrestricted = include.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return FolderSearchFilter(
            includeGlobs: unrestricted ? nil : Self.patterns(include),
            excludeGlobs: Self.patterns(exclude),
            includeHidden: includeHidden
        )
    }

    private static func patterns(_ field: String) -> [String] {
        field.unicodeScalars.split(separator: ",")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

extension FolderSearchModel {
    func matchRange(in result: PresentedResult, at index: Int) -> NSRange? {
        guard isCurrentResult(result), result.match.matches.indices.contains(index) else { return nil }
        return result.match.matches[index].range
    }
}

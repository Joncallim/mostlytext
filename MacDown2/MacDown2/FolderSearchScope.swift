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

extension FolderSearchOrigin {
    /// Recheck only the clicked file and respect the folder search budget.
    /// Earlier edits can change the number of hits before this exact range.
    /// This includes regex and whole-word context outside the selected span.
    /// Do not retain a second copy of every matching file in the sidebar.
    func containsHit(_ range: NSRange, in owner: WindowController, target: FolderRevealTarget) async -> Bool {
        guard let row = presentedResult, selection?.admits(owner) == true,
              row.match.matches.contains(where: { $0.range == range }),
              let text = owner.model.activeDocument?.text else { return false }
        let query = controller.folderSearchModel.query
        let options = controller.folderSearchModel.scope.options
        let limit = WorkspaceSearchEngine.defaultMaxMatches
        let check = Task.detached(priority: .userInitiated) {
            let matches = try? TextSearchEngine.matches(in: text, query: query, options: options, matchLimit: limit)
            return matches?.contains { $0.range == range } == true
        }
        let found = await withTaskCancellationHandler {
            await check.value
        } onCancel: {
            check.cancel()
        }
        return found && !Task.isCancelled && isCurrent && admitsResult(in: owner, target: target)
    }

    /// A new window must still hold the clean load. Existing editors can
    /// have local changes if the exact hit has just been checked above.
    func admitsResult(in owner: WindowController, target: FolderRevealTarget?) -> Bool {
        guard presentedResult != nil else { return true }
        guard let id = owner.model.tabStore.activeTabID else { return false }
        if let target {
            return target.isCurrent(in: owner, for: id)
        }
        return owner.model.activeDocument?.state == .clean
    }
}

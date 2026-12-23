import AppKit
import Combine
import EditorCore
import FileCore

extension ExternalFileController {
    var isComposing: Bool {
        boundEditor?.textView.hasMarkedText() == true
    }

    /// The binding still contains pre-composition text. Defer both sides of a clean reload.
    /// An AppKit edit or the editor's cancellation repair posts didChange synchronously.
    /// Re-enter on the next main-actor turn, after the delegate has published any edit.
    func deferReloadForComposition() -> Bool {
        guard let view = boundEditor?.textView, view.hasMarkedText(), let url = boundURL else { return false }
        let generation = lifecycleGeneration
        compositionRefresh = NotificationCenter.default.publisher(for: NSText.didChangeNotification, object: view)
            .sink { [weak self, weak view] _ in
                Task { @MainActor [weak self, weak view] in
                    guard let self, let view, compositionRefresh != nil,
                          isBindingCurrent(generation: generation, url: url),
                          boundEditor?.textView === view, !view.hasMarkedText() else { return }
                    compositionRefresh = nil
                    await monitor.requestRefresh(expectedURL: url, bindingToken: generation)
                }
            }
        return true
    }

    /// Recovery has already prepared the new lifetime. Follow the verified identity,
    /// but leave the old revision and committed bytes together until the new monitor's
    /// initial read can reconcile them. The IME may have started during either await.
    func replacementForMove(_ move: PendingMove) -> FileDocument {
        guard isComposing, !move.replacement.text.isExactlyEqual(to: move.source.text) else {
            return move.replacement
        }
        return move.source.renamed(to: move.snapshot.revision.url, recoveryEpoch: move.replacement.recoveryEpoch)
    }
}

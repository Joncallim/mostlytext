import Combine
import FileCore
import Foundation

/// Content-derived status metrics (#183 F16). Large-document computation runs
/// off the editor's actor and is published only for the current revision.
public struct EditorDocumentMetrics: Equatable, Sendable {
    private let characters: CharacterIndex
    public let characterCount: Int
    public let wordCount: Int
    public let lineEndings: LineEndingProfile

    public init(of text: String) {
        self.init(of: text, stopIf: { false })
    }

    init(of text: String, stopIf: @escaping () -> Bool) {
        characters = CharacterIndex(text, stopIf: stopIf)
        characterCount = characters.count
        wordCount = Self.wordCount(in: text, stopIf: stopIf)
        lineEndings = stopIf() ? LineEndingProfile() : LineEndingProfile(detecting: text)
    }

    /// Number of displayed graphemes touched by a UTF-16 range. A native
    /// selection normally starts and ends at a character boundary. If a
    /// programmatic selection splits a character, count that character once.
    public func characterCount(in range: NSRange, documentLength: Int) -> Int? {
        guard documentLength == characters.length,
              range.location >= 0, range.length >= 0, range.location <= documentLength,
              range.length <= documentLength - range.location else { return nil }
        guard range.length > 0 else { return 0 }
        let first = characters.starts(before: range.location + 1) - 1
        return characters.starts(before: NSMaxRange(range)) - first
    }

    /// Foundation's own word-boundary logic. `nonisolated` is required:
    /// `enumerateSubstrings` may invoke its block off the actor executor.
    public nonisolated static func wordCount(in text: String) -> Int {
        wordCount(in: text, stopIf: { false })
    }

    nonisolated static func wordCount(in text: String, stopIf: @escaping () -> Bool) -> Int {
        guard !text.isEmpty else { return 0 }
        var count = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, stop in
            if (count & 0xFF) == 0, stopIf() {
                stop = true
                return
            }
            count += 1
        }
        return count
    }
}

/// A bit marks each extended grapheme start. The running count before
/// each group of 64 UTF-16 units makes even a one-line Select All constant
/// work on the editor actor. Storage is 16 bytes per group on macOS.
private struct CharacterIndex: Equatable, Sendable {
    private struct Group: Equatable, Sendable {
        let preceding: Int
        var starts: UInt64 = 0
    }

    private var groups: [Group] = []
    private(set) var count = 0
    private(set) var length = 0

    init(_ text: String, stopIf: () -> Bool) {
        for character in text {
            if count & 1023 == 0, stopIf() {
                return
            }
            let group = length / 64
            while groups.count <= group {
                groups.append(Group(preceding: count))
            }
            groups[group].starts |= 1 << (length % 64)
            count += 1
            length += character.utf16.count
        }
    }

    func starts(before offset: Int) -> Int {
        let index = offset / 64
        // The last grapheme can itself span several groups.
        guard index < groups.count else { return count }
        let group = groups[index]
        let mask = (UInt64(1) << (offset % 64)) - 1
        return group.preceding + (group.starts & mask).nonzeroBitCount
    }
}

/// Publishes metrics for a frozen text snapshot without blocking the editor.
/// A newer edit retires older work even when Foundation's word enumerator
/// cannot stop midway through its scan.
/// Foundation may invoke its enumeration block outside the Swift task's
/// executor. A locked token makes cancellation visible on that callback too.
final class EditorMetricsCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    func isCancelled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

@MainActor
public final class EditorDocumentMetricsStore: ObservableObject {
    @Published private var published: EditorDocumentMetrics?
    private var publishedRevision: UInt64?
    private var requestedRevision: UInt64?
    private var requestedLength = 0
    private var work: Task<Void, Never>?
    private var compositionRefresh: Task<Void, Never>?
    private var retiredWork: Task<Void, Never>?
    private var cancellation: EditorMetricsCancellation?
    private let compute: @Sendable (String, EditorMetricsCancellation) async -> EditorDocumentMetrics
    /// Completed scans accepted for the current revision (test-observable).
    private(set) var computationCount = 0

    public init() {
        compute = { text, cancellation in
            EditorDocumentMetrics(of: text, stopIf: cancellation.isCancelled)
        }
    }

    init(compute: @escaping @Sendable (String, EditorMetricsCancellation) async -> EditorDocumentMetrics) {
        self.compute = compute
    }

    deinit {
        compositionRefresh?.cancel()
        cancellation?.cancel()
        work?.cancel()
        retiredWork?.cancel()
    }

    public func metrics(for revision: UInt64) -> EditorDocumentMetrics? {
        publishedRevision == revision ? published : nil
    }

    public func request(revision: UInt64, length: Int, text: () -> String) {
        guard requestedRevision != revision || requestedLength != length else { return }
        requestedRevision = revision
        requestedLength = length
        retiredWork = work
        cancellation?.cancel()
        work?.cancel()
        let compute = compute
        let frozen = text()
        let cancellation = EditorMetricsCancellation()
        self.cancellation = cancellation
        work = Task.detached(priority: .utility) { [weak self] in
            let result = await compute(frozen, cancellation)
            guard !cancellation.isCancelled(), !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, requestedRevision == revision,
                      requestedLength == length else { return }
                publishedRevision = revision
                computationCount += 1
                published = result
            }
        }
    }

    /// AppKit can remove marked text, insert the final replacement and
    /// unmark again in the same event. Read only after that event returns.
    func resumeAfterComposition(in system: EditorTextSystem) {
        compositionRefresh?.cancel()
        compositionRefresh = Task { @MainActor [weak system] in
            guard !Task.isCancelled, let system, !system.isDetachedFromEditorView else { return }
            system.requestDocumentMetrics()
        }
    }

    func settle() async {
        await compositionRefresh?.value
        await work?.value
    }

    func settleRetired() async {
        await retiredWork?.value
    }
}

public extension EditorTextSystem {
    var documentMetricsStore: EditorDocumentMetricsStore {
        metricsStore
    }

    /// Copies a stable text value on the main actor, then runs the three
    /// content-derived scans off-main. Selection changes do not schedule work.
    func requestDocumentMetrics() {
        // Marked bytes share the last committed revision. Cancellation may
        // leave that revision unchanged, so a task keyed by it need not rerun.
        needsMetricsAfterComposition = textView.hasMarkedText()
        guard !needsMetricsAfterComposition else { return }
        metricsStore.request(revision: editRevision, length: liveUTF16Length) { text }
    }

    /// The live text as an `NSString` without a whole-document `String` copy.
    var liveTextSource: NSString {
        assistTextSource ?? (text as NSString)
    }

    private var liveUTF16Length: Int {
        assistTextSource?.length ?? (text as NSString).length
    }
}

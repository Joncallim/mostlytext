import Foundation
import Observation
import os.log

/// Per-document debounce + publish. One per open document, owned via the store.
@MainActor
@Observable
public final class MarkdownParseSession {
    /// Stable for this session's lifetime and never reused. `ObjectIdentifier(session)` is NOT: a freed session's
    /// address is handed to the next one, so two tabs could share an "identity" and a tab switch looked like
    /// the same document.
    public let identity = UUID()

    /// Latest completed parse. nil until the first parse completes.
    public private(set) var document: MarkdownDocument?

    /// The source text that produced `document`. Published in the same mutation
    /// so preview consumers can snapshot the text that corresponds to the AST.
    public private(set) var publishedText: String?

    /// True while a parse Task is pending or running (drives subtle UI later).
    public private(set) var isParsing: Bool = false

    /// Completed-parse counter — exists for the debounce acceptance test.
    public private(set) var completedParseCount: Int = 0

    private let engine: any ParseExecuting
    private var options: MarkdownParseOptions
    private let debounce: Duration
    private var pendingTask: Task<Void, Never>?
    private var pendingGeneration: Int = 0
    private var nextRevision: Int = 1
    // Only setOptions reads this private input. Synthesized observation
    // would compare the entire bridged editor string on each keystroke.
    @ObservationIgnored private var lastText = ""
    private var immediateParseCount = 0
    private var debouncedParseCount = 0

    /// `debounce` is injectable so tests run fast; production uses the default.
    public init(
        engine: any ParseExecuting = ParseEngine(),
        options: MarkdownParseOptions = .default,
        debounce: Duration = .milliseconds(150)
    ) {
        self.engine = engine
        self.options = options
        self.debounce = debounce
    }

    /// An edit burst can admit one speculative parse. Do not rearm it
    /// while replacing cancelled work with another debounced edit.
    @ObservationIgnored private var beganPreparation = false

    /// Publish only after a full quiet interval. When the last result was
    /// large, let the existing worker prepare one result during that interval.
    /// The last published map gives an O(1) size hint even for bridged text.
    public func textDidChange(_ text: String) {
        lastText = text
        isParsing = true
        pendingTask?.cancel()

        // Capture the post-increment value: clearIfCurrent only resets state
        // when no newer schedule has superseded this one, so the stored counter
        // and the captured generation must match for the latest schedule.
        pendingGeneration += 1
        let generation = pendingGeneration

        let revision = nextRevision
        nextRevision += 1

        let start = ContinuousClock.now
        let deadline = start.advanced(by: debounce)
        let canPrepare = !beganPreparation && (document?.sourceMap.utf16Length ?? 0) >= 100_000
        // Absorb consecutive replacements in the same frame before paying for
        // the first full parse. Subsequent changes in this burst wait as usual.
        let admission = canPrepare ? min(start.advanced(by: .milliseconds(16)), deadline) : deadline
        pendingTask = Task<Void, Never> { @MainActor [weak self] in
            defer { self?.clearIfCurrent(generation: generation) }
            do {
                try await Task.sleep(until: admission, tolerance: .milliseconds(1))
            } catch {
                return
            }
            guard let self, !Task.isCancelled, pendingGeneration == generation else { return }
            if admission < deadline {
                beganPreparation = true
            }
            // A cancelled request can still be inside an asynchronous engine
            // that has not returned. Keep that physical work visible even if
            // a newer parse publishes first.
            debouncedParseCount += 1
            defer {
                debouncedParseCount -= 1
                refreshParsingState()
            }
            await parse(text: text, revision: revision, generation: generation, publishAfter: deadline)
        }
    }

    /// Immediate parse, bypassing the debounce (document open, tests).
    /// Cancels any pending debounced parse first. Publishes AND returns.
    ///
    /// If the caller is cancelled or a newer request/cancelPending supersedes
    /// this generation before completion, the result is discarded without publication. This prevents a stale parse for
    /// a tab that SwiftUI has already switched away from from overwriting the
    /// session.
    @discardableResult
    public func parseNow(_ text: String) async -> MarkdownDocument? {
        guard !Task.isCancelled else { return nil }
        lastText = text
        pendingGeneration += 1
        let generation = pendingGeneration
        pendingTask?.cancel()

        immediateParseCount += 1
        defer {
            immediateParseCount -= 1
            refreshParsingState()
        }

        // clearIfCurrent runs before this defer; no suspension point may be
        // inserted between them or the deferred count decrement would race.
        let revision = nextRevision
        nextRevision += 1
        let result = await parse(text: text, revision: revision, generation: generation)
        clearIfCurrent(generation: generation)
        return result
    }

    /// Cancels any pending/running parse without publishing.
    public func cancelPending() {
        pendingTask?.cancel()
        pendingTask = nil
        beganPreparation = false
        pendingGeneration += 1
        refreshParsingState()
    }

    /// Reparse the last text with new options (E13 will call this; tests now).
    public func setOptions(_ options: MarkdownParseOptions) {
        self.options = options
        textDidChange(lastText)
    }

    /// A TextKit-backed string can require per-character access for every
    /// UTF-8 consumer. Prepare one contiguous value after admission and off
    /// the main actor. Keep the exact UTF-8 bytes, including combining marks.
    @concurrent
    private static func contiguousSource(_ text: String) async -> String {
        var source = text
        source.makeContiguousUTF8()
        return source
    }

    @discardableResult
    private func parse(
        text: String, revision: Int, generation: Int,
        publishAfter deadline: ContinuousClock.Instant? = nil
    ) async -> MarkdownDocument? {
        isParsing = true
        defer { refreshParsingState() }

        let source = text.isContiguousUTF8 ? text : await Self.contiguousSource(text)
        guard !Task.isCancelled, pendingGeneration == generation else { return nil }
        let result: MarkdownDocument?
        do {
            result = try await engine.parse(source, options: options, revision: revision)
        } catch is CancellationError {
            result = nil
        } catch {
            os_log("Markdown parse failed: %{public}@", error.localizedDescription)
            result = nil
        }
        // A failed preparation also consumes the burst's allowance. Keep it
        // spent until quiet, even when the engine rejects the input early.
        guard !Task.isCancelled, pendingGeneration == generation else { return nil }
        if let deadline, ContinuousClock.now < deadline {
            try? await Task.sleep(until: deadline, tolerance: .milliseconds(1))
            guard !Task.isCancelled, pendingGeneration == generation else { return nil }
        }
        guard let result, result.revision > (document?.revision ?? 0) else { return nil }
        lastText = source
        document = result
        publishedText = source
        completedParseCount += 1
        return result
    }

    private func clearIfCurrent(generation: Int) {
        guard pendingGeneration == generation else { return }
        pendingTask = nil
        beganPreparation = false
        refreshParsingState()
    }

    /// The session remains busy while scheduled or admitted parse work has not
    /// returned, including a superseded debounced parse.
    private func refreshParsingState() {
        isParsing = pendingTask != nil || immediateParseCount > 0 || debouncedParseCount > 0
    }
}

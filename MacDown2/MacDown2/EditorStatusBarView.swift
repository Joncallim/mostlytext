import EditorCore
import FileCore
import Foundation
import SwiftUI
import Themes

/// The editor status bar (epic-22-implementation.md §6.7, §17 Slice 2b).
///
/// Shows line/column, selected/document character and word count, and
/// indentation mode/width — the three status items with no forward
/// dependency on a later slice. §6.7's scope-correction note records why
/// the epic issue's other status-bar items (multi-selection count,
/// line-ending state, encoding, syntax mode) are deliberately deferred to
/// Slices 3/8/9 rather than stubbed here.
struct EditorStatusBarView: View {
    @Environment(\.locale) private var locale
    /// The live text, uncopied, and its precomputed metrics: a selection-only
    /// re-render does no whole-document work (#183 F16).
    let source: NSString
    let metrics: EditorDocumentMetrics?
    let selectedRange: NSRange
    let lineIndex: EditorLineIndex
    let indentationWidth: Int
    let convertsTabsToSpaces: Bool
    let onGoToLine: () -> Void
    /// The document's encoding and what may be done with it; `nil` (the
    /// default) omits the item, e.g. for callers that only render the
    /// original three status items.
    var encoding: EncodingStatusItem?
    /// The document's line-ending state and the conversion action; `nil`
    /// omits the item.
    var lineEnding: LineEndingStatusItem?
    /// The document's syntax mode and its override action; `nil` omits it.
    var syntaxMode: SyntaxModeStatusItem?
    /// Set while the document's syntax highlighting is reduced for size.
    var reducedHighlighting: ReducedHighlightingNote?

    let palette: ResolvedPresentationPalette?

    init(
        source: NSString,
        metrics: EditorDocumentMetrics?,
        selectedRange: NSRange,
        lineIndex: EditorLineIndex,
        indentationWidth: Int,
        convertsTabsToSpaces: Bool,
        onGoToLine: @escaping () -> Void,
        encoding: EncodingStatusItem? = nil,
        lineEnding: LineEndingStatusItem? = nil,
        syntaxMode: SyntaxModeStatusItem? = nil,
        reducedHighlighting: ReducedHighlightingNote? = nil,
        palette: ResolvedPresentationPalette? = nil
    ) {
        self.source = source
        self.metrics = metrics
        self.selectedRange = selectedRange
        self.lineIndex = lineIndex
        self.indentationWidth = indentationWidth
        self.convertsTabsToSpaces = convertsTabsToSpaces
        self.onGoToLine = onGoToLine
        self.encoding = encoding
        self.lineEnding = lineEnding
        self.syntaxMode = syntaxMode
        self.reducedHighlighting = reducedHighlighting
        self.palette = palette
    }

    /// Convenience for callers (and tests) that only have a `String`.
    init(
        text: String,
        selectedRange: NSRange,
        lineIndex: EditorLineIndex,
        indentationWidth: Int,
        convertsTabsToSpaces: Bool,
        onGoToLine: @escaping () -> Void
    ) {
        self.init(
            source: text as NSString,
            metrics: EditorDocumentMetrics(of: text),
            selectedRange: selectedRange,
            lineIndex: lineIndex,
            indentationWidth: indentationWidth,
            convertsTabsToSpaces: convertsTabsToSpaces,
            onGoToLine: onGoToLine
        )
    }

    /// Not `private`: read directly by `EditorStatusBarViewTests`, which
    /// tests these pure computations without needing a full SwiftUI render
    /// pass (epic-22-implementation.md §6.7's promised status-bar test
    /// coverage).
    var lineColumnText: String {
        lineColumnText(locale: .current)
    }

    func lineColumnText(locale: Locale, bundle: Bundle = .main) -> String {
        let line = lineIndex.line(atUTF16Offset: selectedRange.location)
        let start = lineIndex.lineStartOffsets[line - 1]
        let end = max(start, min(lineIndex.utf16Length, selectedRange.location))
        guard let prefix = characterCount(in: NSRange(location: start, length: end - start)) else { return "—" }
        let column = prefix + 1
        let bundle = ViewLocalizationBundle.resolve(locale: locale, in: bundle)
        return String(localized: "Ln \(line), Col \(column)", bundle: bundle, locale: locale)
    }

    var countText: String {
        countText(locale: .current)
    }

    func countText(locale: Locale, bundle: Bundle = .main) -> String {
        if selectedRange.length > 0 {
            guard let selectedCharacterCount = characterCount(in: selectedRange) else { return "—" }
            return Self.selectedCountText(selectedCharacterCount, bundle: bundle, locale: locale)
        }
        guard let metrics else { return "—" }
        return Self.documentCountText(
            characterCount: metrics.characterCount, wordCount: metrics.wordCount,
            bundle: bundle, locale: locale
        )
    }

    private func characterCount(in range: NSRange) -> Int? {
        let length = source.length
        if let metrics {
            return metrics.characterCount(in: range, documentLength: length)
        }
        // Keep short local counts available while this revision is pending.
        // Never count the whole document or a long line on the editor actor.
        guard range.location >= 0, range.location <= length, range.length >= 0,
              range.length <= length - range.location else { return nil }
        if range.length == 0 {
            return 0
        }
        guard range.length < length, range.length <= 512 else { return nil }
        return source.substring(with: range).count
    }

    static func documentCountText(
        characterCount: Int, wordCount: Int,
        bundle: Bundle = .main, locale: Locale = .current
    ) -> String {
        let bundle = ViewLocalizationBundle.resolve(locale: locale, in: bundle)
        return String(localized: "\(characterCount) characters, \(wordCount) words", bundle: bundle, locale: locale)
    }

    static func selectedCountText(
        _ count: Int, bundle: Bundle = .main, locale: Locale = .current
    ) -> String {
        let bundle = ViewLocalizationBundle.resolve(locale: locale, in: bundle)
        return String(localized: "\(count) selected", bundle: bundle, locale: locale)
    }

    var indentationText: String {
        indentationText(locale: .current)
    }

    func indentationText(locale: Locale, bundle: Bundle = .main) -> String {
        let bundle = ViewLocalizationBundle.resolve(locale: locale, in: bundle)
        return convertsTabsToSpaces
            ? String(localized: "Spaces: \(indentationWidth)", bundle: bundle, locale: locale)
            : String(localized: "Tabs: \(indentationWidth)", bundle: bundle, locale: locale)
    }

    private struct Labels {
        let lineColumn: String
        let count: String
        let indentation: String
    }

    var body: some View {
        // Read the existing metrics/selection once even when several layouts
        // are measured. Whole status items keep their intrinsic readable width.
        let labels = Labels(
            lineColumn: lineColumnText(locale: locale),
            count: countText(locale: locale),
            indentation: indentationText(locale: locale)
        )
        ViewThatFits(in: .horizontal) {
            singleRow(labels)
            stackedRows(labels)
            stackedRows(labels, indentationOnSecondRow: true)
            ScrollView(.horizontal) {
                stackedRows(labels, indentationOnSecondRow: true)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(.caption)
        .foregroundStyle(palette.map { Color(nsColor: $0.statusForeground.nsColor) } ?? Color.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background {
            if let palette {
                Color(nsColor: palette.statusBackground.nsColor)
            } else {
                Rectangle().fill(.regularMaterial)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editorStatusBar")
    }

    private func singleRow(_ labels: Labels) -> some View {
        HStack(spacing: 16) {
            primaryItems(labels)
            Spacer(minLength: 0)
            propertyItems
            indentationItem(labels)
        }
    }

    private func stackedRows(_ labels: Labels, indentationOnSecondRow: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 16) {
                primaryItems(labels)
                Spacer(minLength: 0)
                if !indentationOnSecondRow {
                    indentationItem(labels)
                }
            }
            if indentationOnSecondRow || reducedHighlighting != nil || syntaxMode != nil
                || encoding != nil || lineEnding != nil {
                HStack(spacing: 16) {
                    propertyItems
                    Spacer(minLength: 0)
                    if indentationOnSecondRow {
                        indentationItem(labels)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func primaryItems(_ labels: Labels) -> some View {
        Button(action: onGoToLine) {
            Text(verbatim: labels.lineColumn)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("statusBarLineColumn")
        .help("Go to Line/Column")
        .fixedSize(horizontal: true, vertical: false)

        Text(verbatim: labels.count)
            .accessibilityIdentifier("statusBarCount")
            .fixedSize(horizontal: true, vertical: false)
    }

    private func indentationItem(_ labels: Labels) -> some View {
        Text(verbatim: labels.indentation)
            .accessibilityIdentifier("statusBarIndentation")
            .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private var propertyItems: some View {
        if let reducedHighlighting {
            ReducedHighlightingNoteView(note: reducedHighlighting)
                .fixedSize(horizontal: true, vertical: false)
        }
        if let syntaxMode {
            SyntaxModeStatusItemView(item: syntaxMode)
                .fixedSize(horizontal: true, vertical: false)
        }
        if let encoding {
            EncodingStatusItemView(
                encoding: encoding.metadata,
                isChangeable: encoding.isChangeable,
                onReopen: encoding.onReopen,
                onSave: encoding.onSave
            )
            .fixedSize(horizontal: true, vertical: false)
        }
        if let lineEnding {
            LineEndingStatusItemView(profile: lineEnding.profile, onConvert: lineEnding.onConvert)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    /// Foundation's own word-boundary logic (`enumerateSubstrings`,
    /// `.byWords`) — no new tokenizer, matching this codebase's established
    /// "reuse Foundation before inventing" pattern elsewhere. Not `private`:
    /// read directly by `EditorStatusBarViewTests`.
    ///
    /// `nonisolated` is required, not cosmetic: as a `static` member of a
    /// `View`-conforming type, this would otherwise inherit `@MainActor`
    /// isolation, and `NSString.enumerateSubstringsInRange:options:usingBlock:`
    /// can invoke its block from a thread that never went through Swift's
    /// executor-hopping machinery (confirmed via crash-log analysis: a real,
    /// intermittent `EXC_BREAKPOINT` in `swift_task_checkIsolatedSwift`,
    /// reproduced by `EditorStatusBarViewTests`). This function touches no
    /// actor-isolated state — only its own parameter and a local variable —
    /// so removing the inherited isolation is correct, not a workaround.
    nonisolated static func wordCount(in text: String) -> Int {
        EditorDocumentMetrics.wordCount(in: text)
    }
}

/// Observes the revision-bound result without making the parent editor view
/// depend on a whole-document status scan during a keystroke.
struct EditorStatusBarMetricsObserver<Content: View>: View {
    @ObservedObject var store: EditorDocumentMetricsStore
    let revision: UInt64
    let content: (EditorDocumentMetrics?) -> Content

    var body: some View {
        content(store.metrics(for: revision))
    }
}

/// Inputs for the status bar's encoding indicator.
struct EncodingStatusItem {
    let metadata: FileEncodingMetadata
    let isChangeable: Bool
    let onReopen: (String.Encoding) -> Void
    let onSave: (FileEncodingMetadata) -> Void
}

/// Inputs for the status bar's line-ending indicator.
struct LineEndingStatusItem {
    let profile: LineEndingProfile
    let onConvert: (LineEnding) -> Void
}

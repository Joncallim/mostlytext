import AppKit
import Diagrams
import DiagramsD2
import DiagramsGraphviz
import SwiftUI
import Textual
import Themes

/// Split out from `TextualMarkdownPreview.swift` purely to stay under
/// SwiftLint's `file_length` limit, matching this package's own
/// `DocumentEditorSplitView+Mermaid.swift` precedent (app target) for
/// splitting a large view's supporting code into its own file.
struct BlockView: View {
    let block: PreviewBlock
    let sourceIdentity: String
    let theme: PreviewTheme
    let linkResolver: PreviewLinkResolver
    let resourceImageLoader: PreviewResourceImageLoader?
    let resourceLoadID: UUID?
    @Environment(\.previewOpenDocument) private var openDocument
    let mathContent: PreviewMathContent?
    let onMathSourceAction: (@MainActor @Sendable (UUID, UUID) -> Void)?
    var onHeadingAction: TextualMarkdownPreview.HeadingAction?
    let mermaidFenceView: ((String) -> AnyView)?
    let d2FenceView: ((String) -> AnyView)?
    let graphvizFenceView: ((String) -> AnyView)?

    private var isLiteral: Bool {
        Self.showsLiteralSource(block: block, mathContent: mathContent)
    }

    static func showsLiteralSource(block: PreviewBlock, mathContent: PreviewMathContent?) -> Bool {
        if case .literal? = mathContent?.blocks[block.id] {
            return true
        }
        if case .codeBlock = block.kind {
            return false
        }
        let pending = mathContent == nil || (mathContent?.isPending == true && block.sourceAnchor != nil)
        return pending && block.source.utf8.contains(36)
    }

    private var preparedInput: PreviewMathInput? {
        if case let .parsed(input)? = mathContent?.blocks[block.id] {
            return input
        }
        return nil
    }

    private var usesSourceGuard: Bool {
        preparedInput != nil || (mathContent?.isPending == true && block.sourceAnchor != nil)
    }

    private var contentIdentity: PreviewBlockContentIdentity {
        .init(source: block.source, baseURL: linkResolver.baseURL, input: preparedInput,
              frameID: mathContent?.id, guarded: usesSourceGuard)
    }

    /// Positions distinguish otherwise equal attribute sets on every line.
    /// Keep them for authority and math checks, then omit them from layout.
    private struct DisplayParser: MarkupParser {
        let source: any MarkupParser

        func attributedString(for input: String) throws -> AttributedString {
            let original = try source.attributedString(for: input)
            var display = original
            display.markdownSourcePosition = nil
            // Removing a single key can join runs but cannot split them.
            // Textual needs a separate run for each image and copied link.
            return display.runs.count == original.runs.count ? display : original
        }
    }

    var parser: any MarkupParser {
        if let input = preparedInput {
            let source = PreviewMathMarkupParser(
                input: input, attachments: mathContent?.attachments ?? [:], baseURL: linkResolver.baseURL
            )
            return DisplayParser(source: source)
        }
        if usesSourceGuard {
            return DisplayParser(source: PreviewPendingMarkupParser(baseURL: linkResolver.baseURL))
        }
        // Pending, unknown and generated blocks cannot run another dollar pass.
        return PreviewMarkupParser(baseURL: linkResolver.baseURL, syntaxExtensions: [])
    }

    var body: some View {
        Group {
            if let nativeTOC {
                nativeTOC
                    .tint(theme.linkColor.swiftUIColor)
                    .environment(\.openURL, linkAction)
            } else if block.isOversize || isLiteral {
                // Oversize blocks skip Textual entirely: it has no size limit
                // of its own and is documented to freeze/crash on inputs
                // around 100 KB (see ``PreviewBlock/oversizeByteThreshold``).
                OversizeTextView(source: block.source, blockID: block.id, sourceIdentity: sourceIdentity)
            } else if let mermaidFenceSource = block.mermaidFenceSource, let mermaidFenceView {
                mermaidFenceView(mermaidFenceSource)
            } else if let d2FenceSource = block.d2FenceSource, let d2FenceView {
                d2FenceView(d2FenceSource)
            } else if let graphvizFenceSource = block.graphvizFenceSource, let graphvizFenceView {
                graphvizFenceView(graphvizFenceSource)
            } else {
                // `baseURL` resolves relative image sources (e.g.
                // `![plot](images/plot.png)`) during parsing. `linkResolver`
                // carries the same document base URL used to resolve clicked
                // links, so both paths agree on what "relative" means.
                secureOrLegacyText
                    .tint(theme.linkColor.swiftUIColor)
                    .environment(\.openURL, linkAction)
            }
        }
        .foregroundStyle(theme.foreground.swiftUIColor)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var nativeTOC: NativeHeadingTOC? {
        guard block.kind == .custom("toc"), block.sourceAnchor == nil,
              let index = linkResolver.headingIndex, !index.headings.isEmpty else { return nil }
        return NativeHeadingTOC(index: index)
    }

    private var linkAction: OpenURLAction {
        OpenURLAction { url in
            let resolved = linkResolver.resolve(url)
            switch PreviewLinkResolver.action(
                for: resolved, currentDocument: linkResolver.baseURL,
                headingIndex: linkResolver.headingIndex
            ) {
            case .open: NSWorkspace.shared.open(resolved)
            case let .openInApp(document):
                if let openDocument {
                    openDocument(document)
                } else {
                    NSWorkspace.shared.open(document)
                }
            case .reveal: NSWorkspace.shared.activateFileViewerSelecting([resolved])
            case let .internalHeading(heading, identity): onHeadingAction?(heading, identity)
            case .unresolvedInternal, .ignore: break
            }
            return .handled
        }
    }

    private static let denied = PreviewResourceImageLoader()

    @ViewBuilder
    private var secureOrLegacyText: some View {
        let frameID = mathContent?.id
        let action = onMathSourceAction
        // Analysis arrival changes parser/attachment identity even if the
        // authored text is unchanged. The outer scroll-sync block stays stable.
        let content = StructuredText(block.source, parser: parser)
            .id(contentIdentity)
            .textual.attachmentAccessibilityAction { occurrenceID in
                guard let frameID else { return }
                action?(frameID, occurrenceID)
            }
        if resourceImageLoader != nil, block.sourceAnchor != nil,
           PreviewBlockContentIdentity.canKeepTextOnlyState(
               source: block.source, guarded: usesSourceGuard, input: preparedInput
           ) {
            // This subtree never has a reader. Keeping its measured text avoids
            // collapsing a whole page on every edit. Switching branches destroys it.
            content
                .textual.imageAttachmentLoader(Self.denied)
                .textual.emojiAttachmentLoader(Self.denied)
                .textual.textSelection(.enabled)
        } else if let resourceImageLoader {
            // Textual keys its attachment task only by attributed text and can publish after cancellation.
            // A new resource identity must therefore replace its complete state subtree.
            content.id(resourceLoadID)
                .textual.imageAttachmentLoader(resourceImageLoader)
                .textual.emojiAttachmentLoader(resourceImageLoader)
                .textual.textSelection(.enabled)
        } else {
            content
        }
    }

    static func inlineMathContentID(blockSource: String, renderedSource: String) -> String {
        blockSource.contains("$") ? renderedSource : ""
    }
}

extension EnvironmentValues {
    /// Viewport measured outside Preview's scroll content.
    @Entry var previewLiteralViewportHeight: CGFloat = 0
}

private struct OversizeTextView: View {
    let source: String
    let blockID: UUID
    let sourceIdentity: String
    @Environment(\.locale) private var locale

    var body: some View {
        LiteralPieces(
            chunks: OversizeTextChunker.displayChunks(source, locale: locale),
            blockID: blockID,
            sourceIdentity: sourceIdentity
        )
        .id("\(blockID):\(sourceIdentity)")
    }
}

private struct LiteralPieces: View {
    let chunks: [String]
    let blockID: UUID
    let sourceIdentity: String
    @Environment(\.previewLiteralViewportHeight) private var viewportHeight
    @State private var measuredCount = 2

    var body: some View {
        let measured = min(measuredCount, chunks.count)
        let split = chunks.count - measured
        VStack(alignment: .leading, spacing: 0) {
            if split > 0 {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(0 ..< split, id: \.self) { index in
                        piece(chunks[index], at: index)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(split ..< chunks.count, id: \.self) { index in
                    piece(chunks[index], at: index)
                }
            }
            .onGeometryChange(for: Int?.self) { [viewportHeight] geometry in
                // A short ending below a lazy stack of tall pieces can leave
                // a blank gap above a landing. Measure enough real text to
                // cover the viewport. Neither byte nor glyph counts give height.
                let height = geometry.size.height
                guard split > 0, height > 0, height < viewportHeight else { return nil }
                return measured + min(measured, split)
            } action: { next in
                guard let next, next > measuredCount else { return }
                measuredCount = next
            }
        }
    }

    private func piece(_ chunk: String, at index: Int) -> some View {
        Text(verbatim: chunk)
            .font(.system(.body, design: .monospaced))
            // Respect the proposed wrap width, but never compress a piece
            // vertically. An ellipsis here can hide the last source line.
            .fixedSize(horizontal: false, vertical: true)
            .onAppear {
                PreviewPagingProbe.shared.appearedLiteralPiece(index, in: blockID, sourceIdentity: sourceIdentity)
            }
    }
}

// MARK: - Helpers

extension ThemeColor {
    var swiftUIColor: Color {
        Color(nsColor: nsColor)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

extension PreviewBlock {
    var mermaidFenceSource: String? {
        guard case let .codeBlock(language) = kind,
              let language, language.caseInsensitiveCompare("mermaid") == .orderedSame
        else { return nil }
        return codeBlockContent ?? MermaidFenceContent.stripDelimiters(from: source)
    }

    var d2FenceSource: String? {
        guard case let .codeBlock(language) = kind,
              let language, language.caseInsensitiveCompare("d2") == .orderedSame
        else { return nil }
        return codeBlockContent ?? D2FenceContent.stripDelimiters(from: source)
    }

    private static let graphvizLanguages: Set<String> = ["dot", "graphviz"]

    var graphvizFenceSource: String? {
        guard case let .codeBlock(language) = kind,
              let language, Self.graphvizLanguages.contains(language.lowercased())
        else { return nil }
        return codeBlockContent ?? GraphvizFenceContent.stripDelimiters(from: source)
    }
}

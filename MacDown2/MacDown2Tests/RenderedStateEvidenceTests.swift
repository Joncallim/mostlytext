import AppKit
import Diagrams
import DiagramsD2
import DiagramsGraphviz
import EditorCore
import FileCore
import Highlighting
import JSONSupport
@testable import MacDown2
import MarkdownEngine
import Math
import MathRendering
import OutlineUI
import Preview
import SwiftUI
import Testing
import Themes
import Workspace

/// Render the real E15 surfaces in a local AppKit host. The saved PNGs
/// support manual review. Dimensions and colour variation alone cannot
/// prove that a native control or translated title is complete.
@MainActor
@Suite("Rendered state evidence (E15)")
struct RenderedStateEvidenceTests {
    private static let evidenceDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("MacDown2RenderEvidence", isDirectory: true)

    private static let sampleMarkdown = """
    # Rendered State Evidence

    **Bold**, *italic*, `inline code`, and a [link](https://example.com).

    - A bullet list
    - With a second item

    > A blockquote for good measure.

    ```swift
    let x = 1
    ```

    | A | B |
    |---|---|
    | 1 | 2 |
    """

    private static func renderPNG(
        _ view: some View, named name: String, size: CGSize = CGSize(width: 900, height: 600),
        previewHeading: String? = nil, verify: (NSView) throws -> Void = { _ in }
    ) async throws -> MountedViewCapture {
        try await MountedViewCapture.capture(
            view,
            size: size,
            url: evidenceDirectory.appendingPathComponent("\(name).png"),
            previewHeading: previewHeading,
            verify: verify
        )
    }

    /// Writes raw PNG bytes already produced by a real renderer (math,
    /// Mermaid) directly to the evidence directory.
    private static func writePNG(_ data: Data, named name: String) throws {
        try FileManager.default.createDirectory(at: evidenceDirectory, withIntermediateDirectories: true)
        try data.write(to: evidenceDirectory.appendingPathComponent("\(name).png"))
    }

    // MARK: - Editor / preview states

    @Test func emptyEditorStateRenders() async throws {
        let fixture = try MountedEditor(layout: .editorOnly, text: "")
        defer { fixture.dispose() }
        let result = try await Self.renderPNG(fixture.view, named: "01-empty-editor", verify: fixture.verifyEditor)
        #expect(result.width == 1800 && result.height == 1200)
    }

    @Test func populatedMarkdownEditorStateRenders() async throws {
        let fixture = try MountedEditor(layout: .split(fraction: 0.5), text: Self.sampleMarkdown)
        defer { fixture.dispose() }
        let result = try await Self.renderPNG(
            fixture.view,
            named: "02-populated-editor-split",
            previewHeading: "Rendered State Evidence",
            verify: fixture.verifyEditor
        )
        #expect(result.width == 1800 && result.height == 1200)
        #expect(result.nonBlank, "populated editor+preview split rendered a uniformly blank image")
    }

    @Test func previewOnlyStateRenders() async throws {
        let fixture = try MountedEditor(layout: .previewOnly, text: Self.sampleMarkdown)
        defer { fixture.dispose() }
        let result = try await Self.renderPNG(
            fixture.view,
            named: "03-preview-only",
            previewHeading: "Rendered State Evidence"
        )
        #expect(result.nonBlank, "preview-only rendered a uniformly blank image")
    }

    @Test func populatedEditorDarkModeStateRenders() async throws {
        let fixture = try MountedEditor(layout: .split(fraction: 0.5), text: Self.sampleMarkdown, appearance: .dark)
        defer { fixture.dispose() }
        let result = try await Self.renderPNG(
            fixture.view.environment(\.colorScheme, .dark),
            named: "04-populated-editor-dark", previewHeading: "Rendered State Evidence",
            verify: fixture.verifyEditor
        )
        #expect(result.nonBlank, "dark-mode editor+preview rendered a uniformly blank image")
    }

    /// `colorSchemeContrast`/`accessibilityReduceMotion` are read-only
    /// mirrors of the real system setting in this SDK (SwiftUI does not
    /// expose a `WritableKeyPath` for either -- confirmed by trying it and
    /// letting the compiler reject it, not assumed), so Increase Contrast
    /// and Reduce Motion cannot be forced for a deterministic render
    /// without actually toggling System Settings, which this session does
    /// not have access to (see `RELEASE_EVIDENCE.md`). `legibilityWeight`
    /// (Bold Text) and `dynamicTypeSize` (larger accessibility text sizes)
    /// ARE genuinely settable per-view accessibility conditions, so this
    /// test exercises those instead -- real, controllable accessibility
    /// evidence in place of the two that are not.
    @Test func populatedEditorBoldTextStateRenders() async throws {
        let fixture = try MountedEditor(layout: .split(fraction: 0.5), text: Self.sampleMarkdown)
        defer { fixture.dispose() }
        let result = try await Self.renderPNG(
            fixture.view.environment(\.legibilityWeight, .bold),
            named: "05-populated-editor-bold-text", previewHeading: "Rendered State Evidence",
            verify: fixture.verifyEditor
        )
        #expect(result.nonBlank, "bold-text (legibilityWeight) editor+preview rendered a uniformly blank image")
    }

    @Test func populatedEditorAccessibilityLargeTextStateRenders() async throws {
        let fixture = try MountedEditor(layout: .split(fraction: 0.5), text: Self.sampleMarkdown)
        defer { fixture.dispose() }
        let result = try await Self.renderPNG(
            fixture.view.dynamicTypeSize(.accessibility3),
            named: "06-populated-editor-accessibility-large-text", previewHeading: "Rendered State Evidence",
            verify: fixture.verifyEditor
        )
        #expect(result.nonBlank, "accessibility-large-text editor+preview rendered a uniformly blank image")
    }

    // MARK: - First-run and settings

    @Test func firstRunWelcomeStateRenders() async throws {
        let view = FirstRunView(onStartWriting: {}, onOpenSample: {})
        let result = try await Self.renderPNG(
            view,
            named: "07-first-run-welcome",
            size: CGSize(width: 560, height: 460)
        )
        #expect(result.nonBlank, "first-run welcome screen rendered a uniformly blank image")
    }

    @Test func settingsStateRenders() async throws {
        let result = try await MountedViewCapture.settings(
            locale: .current, url: Self.evidenceDirectory.appendingPathComponent("08-settings.png")
        )
        #expect(result.nonBlank, "settings view rendered a uniformly blank image")
    }

    // MARK: - Notices / errors

    @Test func externalFileConflictNoticeStateRenders() async throws {
        let model = WorkspaceModel(tabStore: TabStore(sessionStore: NoOpSessionStore()))
        let controller = ExternalFileController(
            model: model,
            editorStore: EditorTextSystemStore(),
            identity: "evidence-conflict"
        )
        controller.notice = .conflict
        let result = try await Self.renderPNG(
            ExternalFileStatusView(controller: controller),
            named: "09-external-file-conflict-notice",
            size: CGSize(width: 700, height: 80)
        )
        #expect(result.nonBlank, "conflict notice banner rendered a uniformly blank image")
    }

    @Test func externalFileUnavailableNoticeStateRenders() async throws {
        let model = WorkspaceModel(tabStore: TabStore(sessionStore: NoOpSessionStore()))
        let controller = ExternalFileController(
            model: model,
            editorStore: EditorTextSystemStore(),
            identity: "evidence-unavailable"
        )
        controller.notice = .unavailable(.missingOrMoved)
        let result = try await Self.renderPNG(
            ExternalFileStatusView(controller: controller),
            named: "10-external-file-unavailable-notice",
            size: CGSize(width: 700, height: 80)
        )
        #expect(result.nonBlank, "unavailable notice banner rendered a uniformly blank image")
    }

    // MARK: - Math (via the real production renderer, not a re-implementation)

    @Test func mathInlineAndDisplayStatesRender() throws {
        let context = ExportMathRenderContext(foregroundRed: 0, foregroundGreen: 0, foregroundBlue: 0, pixelScale: 2)
        let inline = MathSpan(range: 0 ..< 1, style: .inline, latex: "E = mc^2")
        let display = MathSpan(range: 0 ..< 1, style: .display, latex: "\\int_0^\\infty e^{-x}\\,dx = 1")

        let inlineImage = try MathImageRenderer.render(span: inline, context: context)
        try Self.writePNG(inlineImage.pngData, named: "11-math-inline")
        #expect(inlineImage.logicalWidth > 0 && inlineImage.logicalHeight > 0)

        let displayImage = try MathImageRenderer.render(span: display, context: context)
        try Self.writePNG(displayImage.pngData, named: "12-math-display")
        #expect(displayImage.logicalWidth > 0 && displayImage.logicalHeight > 0)
    }

    // MARK: - Diagrams (via the real shared renderers -- genuine WebKit/subprocess output)

    @Test func mermaidDiagramStateRenders() async throws {
        let fence = MermaidFence(
            source: "graph LR\n  A[Write] --> B[Preview]\n  B --> C[Export]",
            sourceRange: 0 ..< 0
        )
        let context = MermaidRenderContext(
            foregroundRed: 0, foregroundGreen: 0, foregroundBlue: 0,
            backgroundRed: 1, backgroundGreen: 1, backgroundBlue: 1
        )
        let rendered = try await MermaidPreviewRenderer.shared.render(fence, context: context)
        let pngData = try #require(rendered.pngData, "Mermaid renderer produced no PNG snapshot")
        try Self.writePNG(pngData, named: "13-mermaid-diagram")
        #expect(rendered.naturalWidth > 0 && rendered.naturalHeight > 0)
    }

    @Test func d2DiagramStateRenders() async throws {
        let fence = D2Fence(source: "Write -> Preview -> Export", sourceRange: 0 ..< 0)
        let context = D2RenderContext(
            foregroundRed: 0, foregroundGreen: 0, foregroundBlue: 0,
            backgroundRed: 1, backgroundGreen: 1, backgroundBlue: 1
        )
        let rendered = try await D2PreviewRenderer.shared.render(fence, context: context)
        let image = try #require(NSImage(data: Data(rendered.svg.utf8)), "D2's SVG output did not decode as an image")
        let result = try await Self.renderPNG(
            Image(nsImage: image).resizable().scaledToFit(),
            named: "14-d2-diagram",
            size: CGSize(width: 640, height: 400)
        )
        #expect(result.nonBlank, "D2 diagram rendered a uniformly blank image")
    }

    @Test func graphvizDiagramStateRenders() async throws {
        let fence = GraphvizFence(source: "digraph { Write -> Preview -> Export }", sourceRange: 0 ..< 0)
        let context = GraphvizRenderContext(
            foregroundRed: 0, foregroundGreen: 0, foregroundBlue: 0,
            backgroundRed: 1, backgroundGreen: 1, backgroundBlue: 1
        )
        let rendered = try await GraphvizPreviewRenderer.shared.render(fence, context: context)
        let image = try #require(
            NSImage(data: Data(rendered.svg.utf8)),
            "Graphviz's SVG output did not decode as an image"
        )
        let result = try await Self.renderPNG(
            Image(nsImage: image).resizable().scaledToFit(),
            named: "15-graphviz-diagram",
            size: CGSize(width: 640, height: 400)
        )
        #expect(result.nonBlank, "Graphviz diagram rendered a uniformly blank image")
    }
}

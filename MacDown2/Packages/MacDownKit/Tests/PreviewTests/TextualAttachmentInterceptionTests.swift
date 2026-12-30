import AppKit
import MarkdownEngine
@testable import Preview
import SwiftUI
import Testing
import Textual

private actor AttachmentRecorder {
    private var references: [String] = []

    func record(_ reference: String) {
        references.append(reference)
    }

    func snapshot() -> [String] {
        references
    }
}

private struct ProbeAttachment: Textual.Attachment {
    let description: String

    var body: some View {
        Text(description)
    }

    func sizeThatFits(_: ProposedViewSize, in _: TextEnvironmentValues) -> CGSize {
        CGSize(width: 12, height: 12)
    }
}

private struct RecordingImageLoader: AttachmentLoader {
    let recorder: AttachmentRecorder
    var recordLabels = false

    func attachment(
        for url: URL,
        text: String,
        environment _: ColorEnvironmentValues
    ) async throws -> ProbeAttachment {
        await recorder.record(recordLabels ? text : url.relativeString)
        return ProbeAttachment(description: text)
    }
}

@Suite("Pinned Textual image interception")
@MainActor
struct TextualAttachmentInterceptionTests {
    @Test func mountedStructuredTextPassesAuthoredReferencesToTheCustomLoader() async throws {
        let recorder = AttachmentRecorder()
        let source = """
        ![near](images/plot.png)

        ![remote](https://example.invalid/plot.png)

        ![absolute](file:///tmp/plot.png)

        ![authority](//example.invalid/plot.png)
        """
        let document = URL(fileURLWithPath: "/tmp/mostlytext-probe/document.md")
        let references = try await load(
            source, parser: PreviewMarkupParser(baseURL: document), loader: RecordingImageLoader(recorder: recorder),
            count: 4
        )
        #expect(references.count == 4)
        #expect(references.contains("images/plot.png"))
        #expect(references.contains("https://example.invalid/plot.png"))
        #expect(references.contains("file:///tmp/plot.png"))
        #expect(references.contains("//example.invalid/plot.png"))
    }

    @Test func neighboringImagesKeepBothAlternativeLabelsInTheLoader() async throws {
        let first = "![left](/sample.png)"
        let source = first + "![right](/sample.png)"
        let document = try await ParseEngine().parse(source, revision: 1)
        let block = try #require(PreviewBlock.blocks(from: document, text: source).first)
        let references = [0 ..< first.utf16.count, first.utf16.count ..< source.utf16.count].map {
            PreviewMathInput.Reference(range: $0, destination: "/sample.png", kind: .image)
        }
        let input = try PreviewMathInput(source: source, replacements: [], references: references)
        let parser = BlockView(
            block: block, sourceIdentity: "display", theme: .default(for: .light), linkResolver: .init(),
            resourceImageLoader: nil, resourceLoadID: nil, mathContent: .init(blocks: [block.id: .parsed(input)]),
            onMathSourceAction: nil, onHeadingAction: nil, mermaidFenceView: nil, d2FenceView: nil,
            graphvizFenceView: nil
        ).parser
        let recorder = AttachmentRecorder()
        let labels = try await load(
            source, parser: parser, loader: RecordingImageLoader(recorder: recorder, recordLabels: true),
            count: 2
        )
        #expect(labels.sorted() == ["left", "right"])
    }

    private func load(
        _ source: String, parser: any MarkupParser, loader: RecordingImageLoader, count: Int
    ) async throws -> [String] {
        let view = StructuredText(source, parser: parser)
            .textual.imageAttachmentLoader(loader)
        let hosting = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 400),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.animationBehavior = .none
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        hosting.layoutSubtreeIfNeeded()

        var references: [String] = []
        for _ in 0 ..< 50 {
            references = await loader.recorder.snapshot()
            if references.count == count {
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        return references
    }
}

import AppKit
import EditorCore
import FileCore
import Highlighting
import JSONSupport
@testable import MacDown2
import MarkdownEngine
import OutlineUI
import SwiftUI
import Testing
import Themes
import Workspace

/// Mount production views so the evidence includes native controls.
/// The nonblank checks supplement the frame, label and content checks.
/// Review the PNGs for clipping and contrast in each supported locale.
/// Locale is forced with `.environment(\.locale:)`, which is how SwiftUI
/// resolves `Text()`/`LocalizedStringKey` against a specific locale's
/// `Localizable.xcstrings` entries independent of the host machine's system
/// language -- the same mechanism Xcode's own canvas preview locale trait
/// uses. `fr`/`pl`/`ja` were chosen (see `planning/epic-16-implementation.md`)
/// to cover three materially different CLDR plural-rule families.
@MainActor
@Suite("Pseudo-localization / layout resilience evidence (E16)")
struct PseudoLocalizationLayoutTests {
    private static let evidenceDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("MacDown2LocalizationEvidence", isDirectory: true)

    private static let sampleMarkdown = """
    # Rendered State Evidence
    **Bold**, *italic*, `inline code`, and a [link](https://example.com).
    - A bullet list
    - With a second item
    > A blockquote for good measure.
    """

    /// A synthetic worst-case string: much longer than any real translation
    /// observed so far, to stress fixed-width layout independent of actual
    /// translation quality/length (real German compound nouns can run this
    /// long; this is deliberately longer still).
    private static let pseudoLongLabel =
        "Ẋẋṫřëmëľÿ Ŀõñģ Ṗšëüďõ-Ŀõçäľïžëď Ŀäбëľ Ẅïṫḧ Ṁüçḧ Ṁõřë Ṫëẍṫ Ṫḧäñ Ëñģľïšḧ"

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

    // MARK: - Real, seeded non-English locales (16C acceptance criterion)

    @Test(arguments: ["en", "fr-CA", "ja", "pl"])
    func settingsKeepsAllSixTitlesWithinTheDisplay(_ identifier: String) {
        let titles = SettingsView.Titles(locale: Locale(identifier: identifier))
        let labels = titles.labels
        #expect(labels.count == 6)
        #expect(Set(labels).count == 6)
        if identifier == "fr-CA" {
            #expect(titles.preview == "Aperçu et exportation")
        }
        let base = SettingsView.paneWidth(labels: labels, displayWidth: 1024)
        #expect(base >= SettingsView.contentSize.width)
        let expanded = labels.map { "\($0) \($0)" }
        let wider = SettingsView.paneWidth(labels: expanded, displayWidth: 1024)
        #expect(wider > base)
        #expect(wider <= 992)
        #expect(SettingsView.paneWidth(labels: expanded, displayWidth: 692) <= 660)
    }

    @Test func frenchFolderSearchAndPreviewGrantFitNarrowPanes() throws {
        let path = try #require(Bundle.main.path(forResource: "fr", ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        let prompt = bundle.localizedString(forKey: "Search in Folder…", value: nil, table: nil)
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        #expect((prompt as NSString).size(withAttributes: [.font: font]).width < 140)
        #expect(prompt != "Search in Folder…")

        let document = FileCore.FileDocument(fileURL: URL(fileURLWithPath: "/tmp/french-layout.md"))
        let model = WorkspaceModel(tabStore: TabStore(sessionStore: NoOpSessionStore()))
        let notice = PreviewResourcesNotice(model: model, document: document)
            .environment(\.locale, Locale(identifier: "fr"))
        let narrow = ImageRenderer(content: notice.frame(width: 228))
        let wide = ImageRenderer(content: notice.frame(width: 680))
        let narrowImage = try #require(narrow.cgImage)
        let wideImage = try #require(wide.cgImage)
        #expect(narrowImage.width == 228)
        #expect(narrowImage.height > wideImage.height, "The narrow notice has room to stack its action below the copy")
    }

    @Test(arguments: ["fr", "pl", "ja"])
    func populatedEditorRendersInLocale(_ localeIdentifier: String) async throws {
        let fixture = try MountedEditor(layout: .split(fraction: 0.5), text: Self.sampleMarkdown)
        defer { fixture.dispose() }
        let result = try await Self.renderPNG(
            fixture.view.environment(\.locale, Locale(identifier: localeIdentifier)),
            named: "loc-\(localeIdentifier)-01-populated-editor", previewHeading: "Rendered State Evidence",
            verify: fixture.verifyEditor
        )
        #expect(result.nonBlank, "\(localeIdentifier) populated editor+preview rendered a uniformly blank image")
    }

    @Test func doubledFrenchWelcomeFitsAboveTheActions() async throws {
        let title = "Bienvenue dans MostlyText Bienvenue dans MostlyText"
        let detail = "Un éditeur Markdown natif et rapide pour Mac, "
            + "avec aperçu en direct, formules mathématiques et diagrammes intégrés."
        let view = FirstRunView(
            onStartWriting: {}, onOpenSample: {},
            heading: Text(verbatim: title),
            explanation: Text(verbatim: detail + " " + detail)
        )
        _ = try await Self.renderPNG(
            view.environment(\.locale, Locale(identifier: "fr")),
            named: "loc-fr-expanded-welcome",
            size: CGSize(width: 530, height: 380)
        ) { host in
            let elements = HeadingNativeHarness.nodes(in: host).compactMap { MountedElement($0) }
            let heading = try #require(elements.first { $0.text == title })
            let body = try #require(elements.first { $0.text == detail + " " + detail })
            let sample = try #require(elements.first { $0.identifier == "firstRunOpenSampleButton" })
            let start = try #require(elements.first { $0.identifier == "firstRunStartWritingButton" })
            let window = try #require(host.window)
            let visible = window.convertToScreen(host.convert(host.bounds, to: nil))
            let line = NSFont.preferredFont(forTextStyle: .largeTitle).pointSize
            let rendered = heading.frame.height
            let required = 2 * line
            #expect(rendered >= required)
            let paragraphHeight = body.frame.height
            let fourLines = 4 * NSFont.preferredFont(forTextStyle: .body).pointSize
            #expect(paragraphHeight >= fourLines)
            #expect(heading.frame.minY > body.frame.maxY)
            #expect(body.frame.minY > sample.frame.maxY)
            #expect(sample.frame.minY > start.frame.maxY)
            for item in [heading, body, sample, start] {
                #expect(visible.insetBy(dx: -1, dy: -1).contains(item.frame))
            }
        }
    }

    @Test(arguments: ["fr", "pl", "ja"])
    func firstRunWelcomeRendersInLocale(_ localeIdentifier: String) async throws {
        let view = FirstRunView(onStartWriting: {}, onOpenSample: {})
        let result = try await Self.renderPNG(
            view.environment(\.locale, Locale(identifier: localeIdentifier)),
            named: "loc-\(localeIdentifier)-02-first-run",
            size: CGSize(width: 560, height: 460)
        )
        #expect(result.nonBlank, "\(localeIdentifier) first-run welcome screen rendered a uniformly blank image")
    }

    @Test(arguments: ["en", "fr", "pl", "ja"])
    func firstRunSamplePreservesExamplesInLocale(_ localeIdentifier: String) throws {
        let path = try #require(Bundle.main.path(forResource: localeIdentifier, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        let title = bundle.localizedString(forKey: "Welcome to MostlyText", value: nil, table: nil)
        let sample = bundle.localizedString(forKey: "firstRun.sampleDocument", value: nil, table: nil)

        #expect(sample.hasPrefix("# \(title)\n\n"))
        #expect(sample.contains("](https://example.com)"))
        #expect(sample.contains("""
        ```swift
        let greeting = "Hello, Markdown!"
        print(greeting)
        ```
        """))
        #expect(sample.contains(#"\int_0^\infty e^{-x} \, dx = 1"#))
        #expect(sample.contains("```mermaid\ngraph LR\n    Write["))
        #expect(sample.contains("] --> Preview[") && sample.contains("    Preview --> Export["))
    }

    @Test(arguments: ["fr", "pl", "ja"])
    func settingsRendersInLocale(_ localeIdentifier: String) async throws {
        let result = try await MountedViewCapture.settings(
            locale: Locale(identifier: localeIdentifier),
            url: Self.evidenceDirectory.appendingPathComponent("loc-\(localeIdentifier)-03-settings.png")
        )
        #expect(result.nonBlank, "\(localeIdentifier) settings view rendered a uniformly blank image")
    }

    @Test(arguments: ["fr", "pl", "ja"])
    func externalFileNoticesRenderInLocale(_ localeIdentifier: String) async throws {
        let model = WorkspaceModel(tabStore: TabStore(sessionStore: NoOpSessionStore()))
        let controller = ExternalFileController(
            model: model,
            editorStore: EditorTextSystemStore(),
            identity: "loc-evidence-\(localeIdentifier)"
        )
        controller.notice = .conflict
        let result = try await Self.renderPNG(
            ExternalFileStatusView(controller: controller).environment(\.locale, Locale(identifier: localeIdentifier)),
            named: "loc-\(localeIdentifier)-04-external-file-conflict",
            size: CGSize(width: 700, height: 80)
        )
        #expect(result.nonBlank, "\(localeIdentifier) conflict notice banner rendered a uniformly blank image")
    }

    @Test func indentationLabelsUseTheCorrectUnitAcrossTheStepperRange() throws {
        for language in ["en", "fr"] {
            let url = try #require(Bundle.main.url(forResource: language, withExtension: "lproj"))
            let bundle = try #require(Bundle(url: url))
            let locale = Locale(identifier: language)
            for width in 1 ... 8 {
                let label = String(localized: "Indent width: \(width) spaces", bundle: bundle, locale: locale)
                let unit = language == "fr" ? "espace" : "space"
                #expect(label.hasSuffix("\(width) \(unit)\(width == 1 ? "" : "s")"))
            }
        }
    }

    /// The preview-budget diagnostic's plural forms:
    /// resolves the exact source key `PreviewContributionAdmission` uses,
    /// through each compiled `.lproj` bundle. `locale:` alone does not force
    /// catalog lookup away from the process language in this test process;
    /// mere inequality between counts would pass even with English fallback.
    @Test(arguments: ["en", "fr", "pl", "ja"])
    func pluralizedPreviewBudgetMessageResolvesInLocale(_ localeIdentifier: String) throws {
        let path = try #require(Bundle.main.path(forResource: localeIdentifier, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        func resolved(count: Int) -> String {
            String(AttributedString(
                localized: """
                ^[\(count) valid placement](inflect: true) exceeded the preview budget \
                and remain as authored source
                """,
                bundle: bundle,
                locale: Locale(identifier: localeIdentifier)
            ).characters)
        }

        let expectedForms: [(count: Int, phrase: String)] = switch localeIdentifier {
        case "en": [
                (1, "valid placement exceeded the preview budget and remains as authored source"),
                (2, "valid placements exceeded the preview budget and remain as authored source"),
            ]
        case "fr": [(0, "emplacement valide"), (1, "emplacement valide"), (2, "emplacements valides")]
        case "pl": [
                (1, "prawidłowe umieszczenie"),
                (2, "prawidłowe umieszczenia"),
                (5, "prawidłowych umieszczeń"),
            ]
        case "ja": [(1, "件の有効な配置"), (3, "件の有効な配置")]
        default: []
        }
        #expect(!expectedForms.isEmpty, "No plural expectations for \(localeIdentifier)")
        for (count, phrase) in expectedForms {
            let text = resolved(count: count)
            #expect(text.contains(phrase), "\(localeIdentifier) count=\(count) chose the wrong catalog form: \(text)")
            #expect(text.contains(String(count)), "\(localeIdentifier) count=\(count) lost its substituted count")
            #expect(!text.contains("(inflect:"), "\(localeIdentifier) count=\(count) leaked inflection markup")
        }
    }

    // MARK: - Structural layout resilience (synthetic worst-case length)

    /// `ShortcutHint` is a fixed-width row item (icon + shortcut glyph +
    /// label) -- exactly the kind of UI element real long translations
    /// (German, Polish, Japanese with wide characters) most often clip.
    /// Uses a synthetic label deliberately longer than any real seeded
    /// translation to verify the row grows/wraps rather than clipping
    /// silently. Personally inspect the PNG for actual truncation --
    /// `nonBlank` alone cannot detect clipped-but-still-drawn text.
    @Test func shortcutHintHandlesVeryLongLabel() async throws {
        let view = HStack {
            Text(Self.pseudoLongLabel)
            Spacer()
            Text("⌘⇧⌥N")
        }
        .padding(8)
        .background(Color.white)
        let result = try await Self.renderPNG(
            view, named: "loc-pseudo-01-shortcut-hint", size: CGSize(width: 320, height: 60)
        )
        #expect(result.nonBlank, "pseudo-localized shortcut hint rendered a uniformly blank image")
    }

    /// The command-palette-style list row and the sidebar folder-error row
    /// are both narrow, fixed-width contexts fed directly from
    /// `Text(verbatim:)`/`Text()` content -- render with the synthetic long
    /// label to check for structural (not just cosmetic) layout breakage.
    @Test func narrowListRowHandlesVeryLongLabel() async throws {
        let view = List {
            Text(Self.pseudoLongLabel)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(width: 260, height: 44)
        let result = try await Self.renderPNG(
            view, named: "loc-pseudo-02-narrow-list-row", size: CGSize(width: 260, height: 44)
        ) { host in
            #expect(HeadingNativeHarness.nodes(in: host).contains { $0 is NSTableView },
                    "The capture must include the actual list")
        }
        #expect(result.nonBlank, "pseudo-localized narrow list row rendered a uniformly blank image")
    }
}

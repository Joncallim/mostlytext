import AppKit
import SwiftUI

/// One task per mounted block. Keep the shared renderer and its cache outside
/// the view. Only the attempt, its diagnostic and the visible image live here.
struct DiagramPreviewBlock: View {
    enum Output {
        case rendered(NSImage, width: Double, height: Double, svg: String)
        case failed(DiagramFailurePresentation)
    }

    let source: String
    let fingerprint: String
    let identifier: String
    let render: @MainActor () async -> Output?

    var body: some View {
        Presentation(block: self)
            .id(Request(source: source, fingerprint: fingerprint))
    }

    /// The renderer keys its work on the supplied bytes. A canonically
    /// equivalent spelling can still produce different SVG and copy text.
    private struct Request: Hashable {
        let source: String
        let fingerprint: String

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.fingerprint == rhs.fingerprint && lhs.source.utf8.elementsEqual(rhs.source.utf8)
        }
    }

    private struct Presentation: View {
        let block: DiagramPreviewBlock

        @Environment(\.locale) private var locale
        @State private var output: Output?
        @State private var attempt = 0

        var body: some View {
            let current = attempt
            VStack(spacing: 0) {
                switch output {
                case nil:
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .center)
                        .accessibilityIdentifier(block.identifier + "Loading")
                case let .rendered(image, width, height, svg):
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: min(width, 640), maxHeight: height)
                        .accessibilityLabel(Text(verbatim: block.source))
                        .accessibilityIdentifier(block.identifier + "Image")
                        .contextMenu {
                            Button("Copy as SVG") {
                                guard current == attempt, case .rendered = output else { return }
                                DiagramClipboard.copySVG(svg)
                            }
                            .accessibilityIdentifier(block.identifier + "CopyAsSVG")
                        }
                case let .failed(failure):
                    diagnostic(failure, current: current)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .task(id: current) {
                guard !Task.isCancelled, current == attempt, output == nil else { return }
                let result = await block.render()
                guard !Task.isCancelled, current == attempt else { return }
                output = result
            }
            // Invalidate any retained action (including an open context menu).
            // SwiftUI cancels the view task on removal or identity change.
            .onDisappear { attempt &+= 1 }
        }

        private func diagnostic(_ failure: DiagramFailurePresentation, current: Int) -> some View {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("This diagram could not be rendered.")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier(block.identifier + "Error")
                    if failure.offersRetry {
                        Button("Retry") {
                            guard current == attempt, case let .failed(reason) = output,
                                  reason.offersRetry else { return }
                            output = nil
                            attempt &+= 1
                        }
                        .accessibilityIdentifier(block.identifier + "Retry")
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.orange.opacity(0.1))
            .help(Text(verbatim: failure.message(locale: locale)))
        }
    }
}

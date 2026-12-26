import AppKit
import SwiftUI

/// One task per mounted block. Keep the shared renderer and its cache outside
/// the view. Only the attempt, its diagnostic and the visible image live here.
struct DiagramPreviewBlock: View {
    enum Output {
        case rendered(NSImage, width: Double, height: Double, svg: String)
        case failed(DiagramFailurePresentation)
    }

    /// Store byte identity on the outer engine adapter. SwiftUI can compare
    /// that view before evaluating its body. Swift String equality would
    /// skip a replacement that only changed Unicode normalization.
    struct Request: Hashable {
        let source: String
        private let bytes: Data
        private let fingerprint: String

        init(_ source: String, fingerprint: String) {
            self.source = source
            bytes = Data(source.utf8)
            self.fingerprint = fingerprint
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.fingerprint == rhs.fingerprint && lhs.bytes == rhs.bytes
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(fingerprint)
            hasher.combine(bytes)
        }
    }

    let request: Request
    let identifier: String
    let render: @MainActor () async -> Output?

    var body: some View {
        Presentation(block: self)
            .id(request)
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
                        .accessibilityLabel(Text(verbatim: block.request.source))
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
            ViewThatFits(in: .horizontal) {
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
                            retryButton(current: current)
                                .labelStyle(.titleOnly)
                                .fixedSize()
                        }
                    }
                }
                .frame(idealWidth: 168, alignment: .leading)
                .padding(.horizontal, 12)

                // A split pane can leave under 50 points after its insets.
                // Keep both accessible names when only the symbols fit.
                VStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .accessibilityLabel(Text("This diagram could not be rendered."))
                        .accessibilityIdentifier(block.identifier + "Error")
                    if failure.offersRetry {
                        retryButton(current: current)
                            .labelStyle(.iconOnly)
                            .help(Text("Retry"))
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .background(.orange.opacity(0.1))
            .help(Text(verbatim: failure.message(locale: locale)))
        }

        private func retryButton(current: Int) -> some View {
            Button("Retry", systemImage: "arrow.clockwise") {
                guard current == attempt, case let .failed(reason) = output, reason.offersRetry else { return }
                output = nil
                attempt &+= 1
            }
            .accessibilityIdentifier(block.identifier + "Retry")
        }
    }
}

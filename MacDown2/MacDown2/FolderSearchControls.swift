import SwiftUI
import TextSearch

struct FolderSearchControls: View {
    @Binding var scope: FolderSearchScope
    @State private var showingOptions = false

    var body: some View {
        Button {
            showingOptions.toggle()
        } label: {
            Image(systemName: scope == FolderSearchScope()
                ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("folderSearchOptions")
        .accessibilityLabel("Search Options")
        .help("Search Options")
        .popover(isPresented: $showingOptions) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Case Sensitive", isOn: $scope.options.isCaseSensitive)
                    .accessibilityIdentifier("folderSearchCase")
                Toggle("Whole Word", isOn: $scope.options.isWholeWord)
                    .accessibilityIdentifier("folderSearchWord")
                Toggle("Regular Expression", isOn: $scope.options.isRegex)
                    .accessibilityIdentifier("folderSearchRegex")
                Divider()
                Toggle("Include hidden files", isOn: $scope.includeHidden)
                    .accessibilityIdentifier("folderSearchHidden")
                Text("Include files").font(.caption)
                TextField("Include files", text: $scope.include)
                    .accessibilityIdentifier("folderSearchInclude")
                Text("Exclude files").font(.caption)
                TextField("Exclude files", text: $scope.exclude)
                    .accessibilityIdentifier("folderSearchExclude")
                Text("Separate patterns with commas, like *.md, *.txt. Exclusions take priority.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Clear Filters") { scope = FolderSearchScope() }
                    .disabled(scope == FolderSearchScope())
            }
            .toggleStyle(.checkbox)
            .textFieldStyle(.roundedBorder)
            .frame(width: 300)
            .padding()
        }
    }
}

/// Only build a page of controls for a dense file. A button retains the
/// index in its own generation, never an offset into a later results list.
struct FolderSearchLocations: View {
    let result: FolderSearchModel.PresentedResult
    let onOpen: (FolderSearchModel.PresentedResult, Int) -> Void
    @State private var start = 0
    private static let pageSize = 5

    var body: some View {
        let locations = result.match.locations
        let end = min(start + Self.pageSize, locations.count)
        VStack(alignment: .leading, spacing: 3) {
            ForEach(start ..< max(start, end), id: \.self) { index in
                let hit = locations[index]
                Button {
                    onOpen(result, index)
                } label: {
                    HStack(spacing: 5) {
                        Text(verbatim: "\(hit.line):\(hit.column)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .fixedSize()
                        Text(verbatim: hit.excerpt)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Line \(hit.line), column \(hit.column): \(hit.excerpt)")
                .accessibilityIdentifier("folderSearchHit-\(result.match.relativePath)-\(index)")
            }
            if locations.count > Self.pageSize {
                HStack {
                    Button {
                        start = max(0, start - Self.pageSize)
                    } label: {
                        Image(systemName: "chevron.backward")
                    }
                    .accessibilityLabel("Previous matches")
                    .disabled(start == 0)
                    Text(verbatim: "\(start + 1)–\(end)/\(locations.count)")
                        .monospacedDigit()
                    Button {
                        start = end
                    } label: {
                        Image(systemName: "chevron.forward")
                    }
                    .accessibilityLabel("Next matches")
                    .disabled(end == locations.count)
                }
                .buttonStyle(.borderless)
            }
        }
        .font(.caption)
    }
}

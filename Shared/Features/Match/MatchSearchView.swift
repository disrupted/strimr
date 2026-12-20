import SwiftUI

struct MatchSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @State var viewModel: MatchSearchViewModel
    /// Plex says "fix match", Jellyfin "identify".
    let title: String
    /// Offered once a match is applied; nil when the artwork cannot be changed.
    var onChoosePoster: (() -> Void)?

    var body: some View {
        @Bindable var bindableViewModel = viewModel

        TaskModalNavigationView {
            Group {
                if viewModel.appliedCandidate != nil {
                    appliedContent
                } else {
                    searchContent
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("common.actions.cancel") { dismiss() }
                                    .disabled(isApplying)
                            }
                        }
                }
            }
            .taskModalTitle(verbatim: title)
            .alert(item: $bindableViewModel.failure) { failure in
                Alert(
                    title: Text("media.match.error"),
                    message: Text(failure.message),
                    dismissButton: .default(Text("common.actions.done")),
                )
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 560)
        #endif
        // The server would still apply the match after the screen closed.
        .interactiveDismissDisabled(isApplying)
        .task {
            guard !viewModel.hasSearched else { return }
            await viewModel.search()
        }
    }

    private var isApplying: Bool {
        viewModel.applyingCandidateID != nil
    }

    /// Offers a new poster, since the one of the previous match may not suit the new one.
    private var appliedContent: some View {
        ContentUnavailableView {
            Label("media.match.applied", systemImage: "checkmark.circle.fill")
        } description: {
            Text(onChoosePoster == nil ? "media.match.applied.updating" : "media.match.applied.message")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .taskModalActions {
            if let onChoosePoster {
                Button("media.match.choosePoster", action: onChoosePoster)
            }
        } actions: {
            Button("common.actions.done") { dismiss() }
        }
    }

    private var searchContent: some View {
        List {
            Section {
                searchFields
            }
            results
        }
    }

    @ViewBuilder
    private var searchFields: some View {
        TextField("media.match.titleField", text: $viewModel.title)
            .onSubmit(search)
        TextField("media.match.yearField", text: $viewModel.year)
        #if os(iOS)
            .keyboardType(.numberPad)
        #endif
            .onSubmit(search)
        Button(action: search) {
            if viewModel.isSearching {
                ProgressView()
            } else {
                Label("media.match.search", systemImage: "magnifyingglass")
            }
        }
        .disabled(!viewModel.canSearch)
        .tint(.secondary)
    }

    @ViewBuilder
    private var results: some View {
        if let errorMessage = viewModel.errorMessage {
            ContentUnavailableView {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
            } description: {
                Text("common.errors.tryAgainLater")
            }
        } else if viewModel.hasSearched, viewModel.results.isEmpty, !viewModel.isSearching {
            ContentUnavailableView(
                "media.match.empty",
                systemImage: "magnifyingglass",
                description: Text("media.match.empty.description"),
            )
        } else if !viewModel.results.isEmpty {
            Section("media.match.results") {
                ForEach(viewModel.results) { candidate in
                    Button {
                        Task { await viewModel.apply(candidate) }
                    } label: {
                        MatchCandidateRow(
                            candidate: candidate,
                            isApplying: viewModel.applyingCandidateID == candidate.id,
                        )
                    }
                    .disabled(viewModel.applyingCandidateID != nil || viewModel.isSearching)
                }
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 160)
        }
    }

    private func search() {
        Task { await viewModel.search() }
    }
}

private struct MatchCandidateRow: View {
    let candidate: MatchCandidate
    let isApplying: Bool

    private var posterWidth: CGFloat {
        48
    }

    var body: some View {
        HStack(spacing: 16) {
            Color.surfaceSubtle
                .aspectRatio(2 / 3, contentMode: .fit)
                .frame(width: posterWidth)
                .overlay {
                    if let posterURL = candidate.posterURL {
                        ArtworkResourceView(resource: .url(posterURL), contentMode: .fill)
                    } else {
                        Image(systemName: "film")
                            .foregroundStyle(.secondary)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(candidate.title)
                    .foregroundStyle(primaryStyle)
                    .multilineTextAlignment(.leading)
                if let detail {
                    Text(verbatim: detail)
                        .font(.caption)
                        .foregroundStyle(secondaryStyle)
                }
                if candidate.isCurrent {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(accentStyle)
                        Text("media.match.current")
                            .foregroundStyle(secondaryStyle)
                    }
                    .font(.caption)
                }
            }
            Spacer(minLength: 0)
            if isApplying {
                ProgressView()
            }
        }
        .contentShape(Rectangle())
    }

    /// List buttons draw their label in the tint, and focused tvOS buttons turn white, where only hierarchical
    /// styles stay legible.
    private var primaryStyle: AnyShapeStyle {
        AnyShapeStyle(Color.textPrimary)
    }

    private var secondaryStyle: AnyShapeStyle {
        AnyShapeStyle(Color.textSecondary)
    }

    private var accentStyle: AnyShapeStyle {
        AnyShapeStyle(Color.selectionAccent)
    }

    private var detail: String? {
        let parts = [candidate.year.map(String.init), candidate.provider.map(MetadataProviderName.displayName)]
            .compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }
}

/// The match search, then the artwork picker in the same presentation when the user wants a new poster for the new
/// match: presenting it once the search closed could fail when the view that opened the search is gone.
struct MatchSearchFlow: View {
    let search: MatchSearchViewModel
    let title: String
    let makeArtworkPicker: (() -> ArtworkPickerViewModel?)?
    /// Runs after the match or the artwork changed.
    let onChange: () -> Void
    @State private var artworkPicker: ArtworkPickerViewModel?

    var body: some View {
        if let artworkPicker {
            ArtworkPickerView(viewModel: artworkPicker)
                .onChange(of: artworkPicker.changeCount) { onChange() }
        } else {
            MatchSearchView(
                viewModel: search,
                title: title,
                onChoosePoster: makeArtworkPicker.map { make in { artworkPicker = make() } },
            )
            .onChange(of: search.appliedCandidate) {
                if search.appliedCandidate != nil {
                    onChange()
                }
            }
        }
    }
}

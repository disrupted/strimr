import SwiftUI

struct LibraryPlaylistsView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(MediaServices.self) private var mediaServices: MediaServices?
    @State var viewModel: LibraryPlaylistsViewModel
    let onSelectMedia: (MediaDisplayItem) -> Void

    init(
        viewModel: LibraryPlaylistsViewModel,
        onSelectMedia: @escaping (MediaDisplayItem) -> Void = { _ in },
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectMedia = onSelectMedia
    }

    var body: some View {
        CardGrid(
            items: viewModel.items,
            isLoading: viewModel.isLoading,
            topInset: 32,
            onSelect: onSelectMedia,
            onItemAppeared: { media in
                guard media == viewModel.items.last else { return }
                Task { await viewModel.loadMore() }
            },
        )
        .overlay {
            if viewModel.isLoading {
                EmptyView()
            } else if let errorMessage = viewModel.errorMessage, viewModel.items.isEmpty {
                ContentUnavailableView(
                    errorMessage,
                    systemImage: "exclamationmark.triangle.fill",
                    description: Text("common.errors.tryAgainLater"),
                )
                .symbolRenderingMode(.multicolor)
            } else if viewModel.items.isEmpty {
                ContentUnavailableView(
                    "library.browse.empty.title",
                    systemImage: "square.grid.2x2.fill",
                    description: Text("library.browse.empty.description"),
                )
            }
        }
        .task {
            await viewModel.load()
        }
        .onAppear {
            Task { await viewModel.refreshIfNeeded() }
        }
        .onChange(of: scenePhase) { _, newValue in
            guard newValue == .active else { return }
            Task { await viewModel.refreshIfNeeded() }
        }
        .onChange(of: mediaServices?.playlistsRevision) {
            Task { await viewModel.refresh() }
        }
    }
}

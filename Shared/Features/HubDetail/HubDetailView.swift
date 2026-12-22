import SwiftUI

struct HubDetailView: View {
    @Environment(SettingsManager.self) private var settingsManager
    @State var viewModel: HubDetailViewModel
    let onSelectMedia: (MediaDisplayItem) -> Void

    var body: some View {
        content
            .navigationTitle(viewModel.hub.title)
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #elseif os(tvOS)
            .toolbar(.hidden, for: .navigationBar)
        #endif
            .overlay {
                if viewModel.isLoading, viewModel.items.isEmpty {
                    EmptyView()
                } else if let errorMessage = viewModel.errorMessage, viewModel.items.isEmpty {
                    ContentUnavailableView(
                        errorMessage,
                        systemImage: "exclamationmark.triangle.fill",
                        description: Text("common.errors.tryAgainLater"),
                    )
                    .symbolRenderingMode(.multicolor)
                } else if viewModel.items.isEmpty, !viewModel.isLoading {
                    ContentUnavailableView(
                        "hub.empty",
                        systemImage: "square.grid.2x2.fill",
                    )
                }
            }
            .task {
                await viewModel.load()
            }
    }

    #if os(tvOS)
        private var content: some View {
            CardGrid(
                items: viewModel.items,
                isLoading: viewModel.isLoading,
                onSelect: onSelectMedia,
                onItemAppeared: { item in
                    Task { await viewModel.loadMoreIfNeeded(currentItem: item) }
                },
            ) {
                PageTitle(title: viewModel.hub.title)
            }
        }
    #else
        private var content: some View {
            ScrollView {
                PosterGrid(spacing: 12, rowSpacing: 16) { cardWidth in
                    if viewModel.isLoading, viewModel.items.isEmpty {
                        PosterSkeletonCards(width: cardWidth, showsLabels: settingsManager.interface.showsCardLabels)
                    }
                    ForEach(viewModel.items, id: \.id) { item in
                        PortraitMediaCard(
                            media: item,
                            width: cardWidth,
                            showsLabels: settingsManager.interface.showsCardLabels,
                        ) {
                            onSelectMedia(item)
                        }
                        .task {
                            await viewModel.loadMoreIfNeeded(currentItem: item)
                        }
                    }

                    if viewModel.isLoadingMore {
                        ProgressView()
                            .frame(width: cardWidth)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
            }
        }
    #endif
}

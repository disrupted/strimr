import SwiftUI

struct LibraryCollectionsView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State var viewModel: LibraryCollectionsViewModel
    let onSelectMedia: (MediaDisplayItem) -> Void

    @FocusState private var focusedCharacterId: String?
    @State private var gridScroller = CardGridScroller()

    init(
        viewModel: LibraryCollectionsViewModel,
        onSelectMedia: @escaping (MediaDisplayItem) -> Void = { _ in },
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectMedia = onSelectMedia
    }

    var body: some View {
        ScrollViewReader { proxy in
            HStack(alignment: .top, spacing: 32) {
                CardGrid(
                    entriesByIndex: viewModel.itemsByIndex.mapValues(LibraryBrowseItem.media),
                    count: viewModel.totalItemCount,
                    isLoading: viewModel.isLoading,
                    topInset: 32,
                    scroller: gridScroller,
                    onSelect: onSelectMedia,
                    onIndexAppeared: { index in
                        Task { await viewModel.loadPagesAround(index: index) }
                    },
                )
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)

                characterColumn(proxy: proxy)
            }
            .overlay {
                if viewModel.isLoading {
                    EmptyView()
                } else if let errorMessage = viewModel.errorMessage, viewModel.itemsByIndex.isEmpty {
                    ContentUnavailableView(
                        errorMessage,
                        systemImage: "exclamationmark.triangle.fill",
                        description: Text("common.errors.tryAgainLater"),
                    )
                    .symbolRenderingMode(.multicolor)
                } else if viewModel.totalItemCount == 0, !viewModel.isLoading {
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
        }
    }

    private func characterColumn(proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 4) {
            ForEach(viewModel.sectionCharacters) { character in
                characterButton(character, proxy: proxy)
            }
        }
        .padding(.trailing, 20)
        .padding(.top, 20)
        .frame(width: 44, alignment: .top)
    }

    private func characterButton(
        _ character: LibraryCollectionsViewModel.SectionCharacter,
        proxy _: ScrollViewProxy,
    ) -> some View {
        let isFocused = focusedCharacterId == character.id
        return Button {
            Task {
                await viewModel.loadPagesAround(index: character.startIndex)
                gridScroller.scrollTo(index: character.startIndex)
            }
        } label: {
            Text(character.title)
                .font(.caption2)
                .frame(width: 32, height: 32)
                .background(isFocused ? Color.surfaceRaised : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: MediaArtworkMetrics.compactCornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .focused($focusedCharacterId, equals: character.id)
        .animation(.easeInOut(duration: 0.2), value: isFocused)
    }
}

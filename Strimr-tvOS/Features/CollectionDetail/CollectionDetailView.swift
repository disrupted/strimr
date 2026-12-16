import Observation
import SwiftUI

struct CollectionDetailView: View {
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(\.scenePhase) private var scenePhase
    @State var viewModel: CollectionDetailViewModel
    @State private var backdropFade = HeaderScrollFade()
    let onSelectMedia: (MediaDisplayItem) -> Void
    let onPlay: (String) -> Void
    let onShuffle: (String) -> Void

    init(
        viewModel: CollectionDetailViewModel,
        onSelectMedia: @escaping (MediaDisplayItem) -> Void = { _ in },
        onPlay: @escaping (String) -> Void = { _ in },
        onShuffle: @escaping (String) -> Void = { _ in },
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectMedia = onSelectMedia
        self.onPlay = onPlay
        self.onShuffle = onShuffle
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let artwork {
                MediaHeroBackgroundView(artwork: artwork, scrollFade: backdropFade)
            }

            CardRails(
                rails: [],
                header: CardRailsHeader(
                    make: { MediaSetHeaderController() },
                    update: { controller, context in
                        (controller as? MediaSetHeaderController)?.model = headerModel(context)
                    },
                ),
                grid: CardRailsGrid(
                    entries: viewModel.items.map(LibraryBrowseItem.media),
                    isLoading: viewModel.isLoading,
                    targetCardWidth: settingsManager.interface.posterSize.gridCardWidth,
                ),
                onHeaderScroll: backdropFade.update,
                onSelect: onSelectMedia,
            )
        }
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
        .toolbar(.hidden, for: .tabBar)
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

    private var artwork: HeroArtwork? {
        let collection = viewModel.collection
        if let path = collection.artPath {
            return HeroArtwork(path: path, owner: .collection(collection))
        }
        return viewModel.items.lazy.compactMap(\.playableItem).first.map {
            HeroArtwork(media: $0, spoilerProtection: settingsManager.interface.spoilerProtection)
        }
    }

    private func headerModel(_ context: CardRailsHeaderContext) -> MediaSetHeaderModel {
        let collection = viewModel.collection
        let facts = [viewModel.elementsCountText, viewModel.yearsText].compactMap(\.self)
        return MediaSetHeaderModel(
            eyebrow: String(localized: "search.badge.collection"),
            title: collection.title,
            facts: facts.isEmpty ? nil : facts.joined(separator: " · "),
            summary: collection.summary,
            artwork: artwork,
            canPlay: viewModel.isLoading || !viewModel.items.isEmpty,
            environment: context.environment,
            onPlay: { onPlay(collection.id) },
            onShuffle: { onShuffle(collection.id) },
        )
    }
}

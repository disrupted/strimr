import Observation
import SwiftUI

struct SeerrMediaDetailView: View {
    @EnvironmentObject private var coordinator: MainCoordinator
    @State var viewModel: SeerrMediaDetailViewModel
    @State private var explore: ExploreDetailViewModel?
    @State private var requestPanel: SeerrPanelState<SeerrMediaRequestViewModel>?
    @State private var managePanel: SeerrPanelState<SeerrManageRequestsViewModel>?
    @State private var expandedSummary: SeerrPanelState<CatalogHeroTextContent>?

    init(viewModel: SeerrMediaDetailViewModel, explore: ExploreDetailViewModel? = nil) {
        _viewModel = State(initialValue: viewModel)
        _explore = State(initialValue: explore)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            SeerrHeroBackgroundView(media: viewModel.media)

            CardRails(
                rails: rails,
                header: CardRailsHeader(
                    make: { [viewModel, explore] in
                        SeerrMediaDetailHeaderController(viewModel: viewModel, explore: explore)
                    },
                    update: { controller, _ in
                        (controller as? SeerrMediaDetailHeaderController)?.model = headerModel
                    },
                ),
                onSelect: { _ in },
            )
        }
        .task {
            await viewModel.loadDetails()
            explore?.adopt(viewModel.media)
            async let exploreLoad: Void? = explore?.load()
            async let ratings: Void = viewModel.loadRatings()
            async let collection: Void = viewModel.loadCollection()
            _ = await (ratings, collection)
            await viewModel.loadRelatedContent()
            _ = await exploreLoad
        }
        .toolbar(.hidden, for: .tabBar)
        .uiKitPresentation(item: $requestPanel) { state, _ in
            SeerrMediaRequestPanel.make(viewModel: state.value, onComplete: reloadAfterRequestChange)
        }
        .uiKitPresentation(item: $managePanel) { state, _ in
            SeerrManageRequestsPanel.make(viewModel: state.value, onComplete: reloadAfterRequestChange)
        }
        .uiKitPresentation(item: $expandedSummary) { [media = viewModel.media] state, environment in
            DetailSummaryController(
                catalog: state.value, backdrop: SeerrHeroBackgroundView(media: media), environment: environment,
            )
        }
    }

    private var headerModel: SeerrMediaDetailHeaderModel {
        SeerrMediaDetailHeaderModel(
            onRequest: { requestPanel = SeerrPanelState(value: $0) },
            onManageRequests: { managePanel = SeerrPanelState(value: $0) },
            onExpandSummary: { expandedSummary = SeerrPanelState(value: $0) },
            onSelectCopy: { coordinator.showMediaDetail($0) },
        )
    }

    private func reloadAfterRequestChange() {
        Task {
            await viewModel.loadDetails()
            await viewModel.loadRelatedContent()
        }
    }

    private var rails: [CardRail] {
        var rails: [CardRail] = []
        if viewModel.media.mediaType == .tv {
            rails.append(episodesRail)
        }
        if viewModel.isLoading || !viewModel.cast.isEmpty {
            var cast = CardRail(id: "cast", title: String(localized: "media.detail.cast.title"), items: [])
            cast.shape = .round
            cast.artworks = viewModel.cast.map { member in
                CardRailArtwork(
                    id: String(member.id),
                    title: member.name ?? "",
                    subtitle: member.character,
                    imageURL: viewModel.castImageURL(for: member, width: 300, height: 300),
                )
            }
            cast.placeholders = 8
            cast.showsDivider = true
            rails.append(cast)
        }
        if let collection = viewModel.collection, let parts = collection.parts, parts.count > 1 {
            var rail = relatedRail(
                id: "collection",
                title: collection.name ?? String(localized: "seerr.detail.collection"),
                items: parts,
                kind: .movie,
            )
            rail.showsDivider = true
            rails.append(rail)
        }
        let kind: ExploreItemKind = viewModel.media.mediaType == .tv ? .show : .movie
        for section in [RelatedSection.recommendations, .similar] {
            var rail = relatedRail(
                id: "\(section)",
                title: section.title,
                items: section.items(in: viewModel),
                kind: kind,
            )
            rail.showsDivider = true
            if rail.exploreItems.isEmpty {
                if let error = section.errorMessage(in: viewModel) {
                    rail.message = CardRailMessage(text: error, isError: true)
                } else if section.isLoading(in: viewModel) || viewModel.isLoading {
                    rail.placeholders = 8
                } else {
                    rail.message = CardRailMessage(text: String(localized: "media.detail.noRelated"))
                }
            }
            rails.append(rail)
        }
        return rails
    }

    private func relatedRail(id: String, title: String, items: [SeerrMedia], kind: ExploreItemKind) -> CardRail {
        var rail = CardRail(id: id, title: title, items: [])
        rail.exploreItems = items.compactMap { SeerrExploreSource.item(from: $0, kind: kind) }
        rail.onSelectExplore = { item in
            guard let media = item.seerrMedia else { return }
            coordinator.showSeerrMediaDetail(media)
        }
        return rail
    }

    private var episodesRail: CardRail {
        var rail = CardRail(id: "episodes", title: "", items: [])
        rail.shape = .episode
        if let error = viewModel.episodesErrorMessage {
            rail.message = CardRailMessage(text: error, isError: true)
        } else if viewModel.episodes.isEmpty {
            if viewModel.isLoadingEpisodes || viewModel.isLoading {
                rail.placeholders = 4
            } else if !viewModel.seasons.isEmpty {
                rail.message = CardRailMessage(text: String(localized: "media.detail.noEpisodes"))
            }
        }
        rail.artworks = viewModel.episodes.map { episode in
            let caption = [viewModel.episodeLabel(for: episode), viewModel.episodeAirDateText(for: episode)]
                .compactMap(\.self).joined(separator: " · ")
            let title = if let name = episode.name, !name.isEmpty {
                name
            } else {
                episode.episodeNumber.map { String(localized: "media.detail.episodeNumber \(String($0))") } ?? ""
            }
            return CardRailArtwork(
                id: String(episode.id),
                title: title,
                subtitle: caption,
                imageURL: viewModel.episodeImageURL(for: episode, width: 780),
            )
        }
        return rail
    }
}

private struct SeerrPanelState<Value>: Identifiable {
    let id = UUID()
    let value: Value
}

private enum RelatedSection {
    case recommendations
    case similar

    var title: String {
        switch self {
        case .recommendations: String(localized: "seerr.detail.recommendations")
        case .similar: String(localized: "seerr.detail.similar")
        }
    }

    func items(in viewModel: SeerrMediaDetailViewModel) -> [SeerrMedia] {
        switch self {
        case .recommendations: viewModel.recommendations
        case .similar: viewModel.similar
        }
    }

    func isLoading(in viewModel: SeerrMediaDetailViewModel) -> Bool {
        switch self {
        case .recommendations: viewModel.isLoadingRecommendations
        case .similar: viewModel.isLoadingSimilar
        }
    }

    func errorMessage(in viewModel: SeerrMediaDetailViewModel) -> String? {
        switch self {
        case .recommendations: viewModel.recommendationsErrorMessage
        case .similar: viewModel.similarErrorMessage
        }
    }
}

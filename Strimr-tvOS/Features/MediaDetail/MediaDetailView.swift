import Observation
import SwiftUI

struct MediaDetailView: View {
    @Environment(MediaServices.self) private var mediaServices
    @Environment(MainCoordinator.self) private var coordinator
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(SharePlayCoordinator.self) private var sharePlayCoordinator
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    @Environment(MediaFocusModel.self) private var focusModel
    @Environment(\.mediaCardActions) private var mediaCardActions
    @Environment(ServerRegistry.self) private var registry
    @Environment(LibraryStore.self) private var libraryStore
    @State var viewModel: MediaDetailViewModel
    @State private var pageColors: ShowPageColors?
    @State private var focusedMedia: MediaItem?
    @State private var contextualEpisodeID: String?
    @State private var hasHandledInitialEpisodePosition = false
    @State private var hasUserSelectedSeason = false
    @State private var lastFocusedEpisodeID: String?
    @State private var hasBrowsedEpisodes = false
    @State private var isShowingSubtitleSearch = false
    @State private var fileInfoMedia: MediaItem?
    @State private var expandedSummaryMedia: MediaItem?
    @State private var manageController = MediaManageController()
    @State private var revealedEpisodeID: String?
    /// Set while an episode picked from the list plays, which the page then stays on.
    @State private var playedEpisodeID: String?
    private let onPlay: (String, MediaKind) -> Void
    private let onPlayFromStart: (String, MediaKind) -> Void
    private let onShuffle: (String, MediaKind) -> Void
    private let onSelectMedia: (MediaDisplayItem) -> Void
    private let onShowItem: (MediaItem) -> Void
    private let onSelectPerson: (Person) -> Void

    init(
        viewModel: MediaDetailViewModel,
        onPlay: @escaping (String, MediaKind) -> Void = { _, _ in },
        onPlayFromStart: @escaping (String, MediaKind) -> Void = { _, _ in },
        onShuffle: @escaping (String, MediaKind) -> Void = { _, _ in },
        onSelectMedia: @escaping (MediaDisplayItem) -> Void = { _ in },
        onShowItem: @escaping (MediaItem) -> Void = { _ in },
        onSelectPerson: @escaping (Person) -> Void = { _ in },
    ) {
        _viewModel = State(initialValue: viewModel)
        if viewModel.isNextEpisodeKnown, let episodeID = viewModel.primaryActionItem?.id,
           viewModel.episodes.contains(where: { $0.id == episodeID })
        {
            _revealedEpisodeID = State(initialValue: episodeID)
            _hasHandledInitialEpisodePosition = State(initialValue: true)
        }
        _pageColors = State(initialValue: ShowPageColors(media: viewModel.media.mediaItem))
        _focusedMedia = State(initialValue: viewModel.media.mediaItem)
        self.onPlay = onPlay
        self.onPlayFromStart = onPlayFromStart
        self.onShuffle = onShuffle
        self.onSelectMedia = onSelectMedia
        self.onShowItem = onShowItem
        self.onSelectPerson = onSelectPerson
    }

    var body: some View {
        @Bindable var bindableViewModel = viewModel

        ZStack(alignment: .topLeading) {
            MediaHeroBackgroundView(media: bindableViewModel.media.mediaItem, page: pageColors)

            CardRails(
                rails: rails,
                header: CardRailsHeader(
                    make: { MediaDetailHeaderController(viewModel: viewModel) },
                    update: { controller, context in
                        (controller as? MediaDetailHeaderController)?.model = headerModel(context)
                    },
                ),
                onSelect: onSelectMedia,
            )
            // Watched and rating changes from a card menu do not bump the media revision the page follows.
            .environment(\.reloadAfterMediaCardAction) { _ in
                Task { await viewModel.refreshSilently() }
            }
            .environment(\.mediaCardActions, cardActions)
            .task(id: EpisodePositionTrigger(
                episodeIDs: viewModel.episodes.map(\.id),
                primaryEpisodeID: viewModel.primaryActionItem?.id,
                isNextEpisodeKnown: viewModel.isNextEpisodeKnown,
            )) {
                await positionOnDeckEpisodeIfNeeded()
            }
        }
        .mediaManagePresentation(manageController, quickActions: viewModel.quickActions)
        .task {
            await bindableViewModel.loadDetailsIfNeeded()
        }
        .task(id: PageColorsTrigger(
            thumbnails: viewModel.episodes.compactMap(\.thumbPath), anchorID: nextEpisodeID,
        )) {
            await updatePageColors()
        }
        .onChange(of: mediaServices.changeRevision) { seenRevision, _ in
            guard !bindableViewModel.wasDeleted else { return }
            let changes = mediaServices.changes(since: seenRevision)
            Task { await bindableViewModel.refreshAfterChanges(changes) }
        }
        .modifier(DismissAfterDeletion(viewModel: viewModel))
        .themeMusic(for: bindableViewModel.media.mediaItem)
        .uiKitPresentation(item: subtitleSearchRequest) { [viewModel] request, environment in
            SubtitleSearchPanel.make(
                request: request,
                titlePlaceholder: viewModel.subtitleSearchTitlePlaceholder,
                settings: environment[SettingsManager.self],
            ) { _ in
                await viewModel.refreshTrackSelectionAfterSubtitleAttachment()
            }
        }
        .uiKitPresentation(item: $expandedSummaryMedia) { [seriesLogoPath, pageColors, viewModel] media, environment in
            DetailSummaryController(
                media: media, logoPath: media.preferredLogoPath ?? seriesLogoPath, pageColors: pageColors,
                badges: viewModel.activeVersionID(for: media) == nil ? [] : viewModel.selectedVersionBadges,
                userRating: viewModel.userRating(for: media),
                environment: environment,
            )
        }
        .ratingPresentation($bindableViewModel.ratingEditor)
        .uiKitPresentation(item: $fileInfoMedia) { [viewModel] media, _ in
            FileInfoPanel.make(viewModel: viewModel, media: media)
        }
        .onChange(of: coordinator.isPresentingPlayer) { _, isPresenting in
            guard !isPresenting else { return }
            revealedEpisodeID = nil
            hasUserSelectedSeason = false
            hasBrowsedEpisodes = false
            if let episodeID = playedEpisodeID {
                playedEpisodeID = nil
                Task { await showEpisode(afterPlaying: episodeID) }
            } else {
                hasHandledInitialEpisodePosition = false
                lastFocusedEpisodeID = nil
                Task { await bindableViewModel.reloadAfterPlayback() }
            }
        }
        .onChange(of: scenePhase) { _, newValue in
            guard newValue == .active else { return }
            Task { await bindableViewModel.refreshIfNeeded() }
        }
        .onAppear {
            Task { await bindableViewModel.refreshIfNeeded() }
        }
        .onChange(of: bindableViewModel.media) { oldValue, newValue in
            if focusedMedia == nil || focusedMedia?.id == oldValue.id {
                focusedMedia = newValue.mediaItem
            }
        }
        .onChange(of: bindableViewModel.episodes) { _, episodes in
            guard let contextualEpisodeID else { return }

            if let refreshedEpisode = episodes.first(where: { $0.id == contextualEpisodeID }) {
                focusedMedia = refreshedEpisode
            } else {
                self.contextualEpisodeID = nil
                if focusedMedia?.id == contextualEpisodeID {
                    focusedMedia = nil
                }
            }
        }
        .onChange(of: bindableViewModel.selectedSeasonId) {
            contextualEpisodeID = nil
        }
        .toolbar(.hidden, for: .tabBar)
        .alert(
            "sharePlay.error.title",
            isPresented: Binding(
                get: { sharePlayCoordinator.errorMessage != nil },
                set: {
                    if !$0 {
                        sharePlayCoordinator.errorMessage = nil
                    }
                },
            ),
        ) {
            Button("common.actions.done") {
                sharePlayCoordinator.errorMessage = nil
            }
        } message: {
            Text(sharePlayCoordinator.errorMessage ?? "")
        }
        .alert(
            "media.detail.watchAction.error.title",
            isPresented: Binding(
                get: { bindableViewModel.watchActionErrorMessage != nil },
                set: {
                    if !$0 {
                        bindableViewModel.watchActionErrorMessage = nil
                    }
                },
            ),
        ) {
            Button("common.actions.done") {
                bindableViewModel.watchActionErrorMessage = nil
            }
        } message: {
            Text(bindableViewModel.watchActionErrorMessage ?? "")
        }
        .alert(
            "explore.watchlist.error.title",
            isPresented: Binding(
                get: { bindableViewModel.watchlistActionErrorMessage != nil },
                set: {
                    if !$0 {
                        bindableViewModel.watchlistActionErrorMessage = nil
                    }
                },
            ),
        ) {
            Button("common.actions.done") {
                bindableViewModel.watchlistActionErrorMessage = nil
            }
        } message: {
            Text(bindableViewModel.watchlistActionErrorMessage ?? "")
        }
        .alert(
            "media.detail.favorite.error.title",
            isPresented: Binding(
                get: { bindableViewModel.favoriteActionErrorMessage != nil },
                set: {
                    if !$0 {
                        bindableViewModel.favoriteActionErrorMessage = nil
                    }
                },
            ),
        ) {
            Button("common.actions.done") {
                bindableViewModel.favoriteActionErrorMessage = nil
            }
        } message: {
            Text(bindableViewModel.favoriteActionErrorMessage ?? "")
        }
        .alert(
            "media.rating.error.title",
            isPresented: Binding(
                get: { bindableViewModel.ratingActionErrorMessage != nil },
                set: {
                    if !$0 {
                        bindableViewModel.ratingActionErrorMessage = nil
                    }
                },
            ),
        ) {
            Button("common.actions.done") {
                bindableViewModel.ratingActionErrorMessage = nil
            }
        } message: {
            Text(bindableViewModel.ratingActionErrorMessage ?? "")
        }
    }

    private var subtitleSearchRequest: Binding<SubtitleSearchRequest?> {
        Binding {
            guard isShowingSubtitleSearch, let ratingKey = viewModel.trackRatingKey else { return nil }
            return SubtitleSearchRequest(itemID: ratingKey, services: mediaServices)
        } set: {
            isShowingSubtitleSearch = $0 != nil
        }
    }

    private var contextualEpisode: MediaItem? {
        guard let contextualEpisodeID else { return nil }
        return viewModel.episodes.first(where: { $0.id == contextualEpisodeID })
    }

    private var showsEpisodes: Bool {
        [.show, .season].contains(viewModel.media.type)
    }

    private var heroMedia: MediaItem {
        if let focusedMedia, focusedMedia.type == .season {
            return focusedMedia
        }
        return contextualEpisode ?? focusedMedia ?? viewModel.media.mediaItem
    }

    /// Plex only returns a logo on the series itself, so its episodes and seasons borrow it from the loaded series.
    private var seriesLogoPath: String? {
        (viewModel.parentSeries ?? viewModel.media).mediaItem.logoPath
    }

    /// Badges of the version that would play, once its tracks are loaded for the item the hero shows.
    private var heroBadges: [String]? {
        guard viewModel.activeVersionID(for: heroMedia) != nil else { return nil }
        return viewModel.selectedVersionBadges
    }

    private func headerModel(_ context: CardRailsHeaderContext) -> MediaDetailHeaderModel {
        MediaDetailHeaderModel(
            heroMedia: heroMedia,
            seriesLogoPath: seriesLogoPath,
            heroBadges: heroBadges,
            showsEpisodes: showsEpisodes,
            showsSeasons: viewModel.media.type == .show,
            pageColors: pageColors,
            isActivatingSharePlay: sharePlayCoordinator.isActivating,
            environment: context.environment,
            cardMenu: context.menu,
            manage: manageController,
            onPlay: handlePlay,
            onExpandSummary: { expandedSummaryMedia = $0 },
            onPlayFromStart: handlePlayFromStart,
            onPlayCopy: { copy in
                guard let services = registry.services(for: copy.server) else { return }
                Task {
                    await PlaybackLauncher(services: services, coordinator: coordinator)
                        .play(ratingKey: copy.media.id, type: copy.media.type)
                }
            },
            onShuffle: handleShuffle,
            onSharePlay: { Task { await activateSharePlay() } },
            onShowFileInfo: { fileInfoMedia = viewModel.media.mediaItem },
            onSearchSubtitles: { isShowingSubtitleSearch = true },
            onSelectSeason: { season in
                if season.id != viewModel.selectedSeasonId {
                    hasUserSelectedSeason = true
                }
                Task { await viewModel.selectSeason(id: season.id) }
            },
            onFocusSeason: { season in
                focusModel.settle {
                    if let season {
                        focusedMedia = season
                    } else if viewModel.seasons.contains(where: { $0.id == focusedMedia?.id }) {
                        focusedMedia = nil
                    }
                }
            },
        )
    }

    private var rails: [CardRail] {
        var rails: [CardRail] = []
        if showsEpisodes {
            rails.append(episodesRail)
        }
        if viewModel.isLoadingCast || !viewModel.cast.isEmpty {
            var cast = CardRail(id: "cast", title: String(localized: "media.detail.cast.title"), items: [])
            cast.shape = .round
            cast.people = viewModel.cast
            cast.onSelectPerson = onSelectPerson
            cast.placeholders = 8
            rails.append(cast)
        }
        if !viewModel.extras.isEmpty {
            var extras = CardRail(
                id: "extras",
                title: String(localized: "media.detail.extras"),
                items: viewModel.extras.map(MediaDisplayItem.playable),
            )
            extras.shape = .landscape
            extras.onSelect = { onPlay($0.id, .clip) }
            rails.append(extras)
        }
        if viewModel.relatedHubs.isEmpty || viewModel.relatedHubsErrorMessage != nil {
            var status = CardRail(id: "related", title: "", items: [])
            status.message = if let error = viewModel.relatedHubsErrorMessage {
                CardRailMessage(text: error, isError: true)
            } else if viewModel.isLoadingRelatedHubs {
                CardRailMessage(text: String(localized: "media.detail.loadingRelated"), isLoading: true)
            } else {
                CardRailMessage(text: String(localized: "media.detail.noRelated"))
            }
            rails.append(status)
        } else {
            for hub in viewModel.relatedHubs {
                var rail = CardRail(id: "hub-\(hub.id)", title: hub.title, items: hub.items)
                if hub.canShowViewAll {
                    rail.onViewAll = { coordinator.showHubDetail(hub) }
                }
                rails.append(rail)
            }
        }
        return rails
    }

    private var episodesRail: CardRail {
        var rail = CardRail(id: "episodes", title: "", items: [])
        rail.shape = .episode
        if let error = viewModel.episodesErrorMessage {
            rail.message = CardRailMessage(text: error, isError: true)
            return rail
        }
        guard !viewModel.episodes.isEmpty else {
            if viewModel.isLoadingEpisodes || viewModel.isLoading {
                rail.placeholders = 4
            } else {
                rail.message = CardRailMessage(text: String(localized: "media.detail.noEpisodes"))
            }
            return rail
        }
        let spoilerProtection = settingsManager.interface.spoilerProtection
        let onDeckID = viewModel.onDeckItem?.id
        rail.items = viewModel.episodes.map(MediaDisplayItem.playable)
        rail.episodeDetails = viewModel.episodes.reduce(into: [:]) { details, episode in
            let number = episode.index.map { String(localized: "media.detail.episodeNumber \(String($0))") }
                ?? String(localized: "search.fallback.episode")
            let badge: String? = if episode.id != onDeckID {
                nil
            } else if viewModel.progressFraction(for: episode) != nil {
                String(localized: "media.detail.episode.inProgress")
            } else {
                String(localized: "media.detail.episode.upNext")
            }
            details[episode.id] = MediaCardCell.EpisodeDetails(
                eyebrow: [number, viewModel.runtimeText(for: episode)].compactMap(\.self).joined(separator: " · "),
                artworkPath: viewModel.artworkPath(for: episode, spoilerProtection: spoilerProtection),
                badge: badge,
            )
        }
        rail.offersDetails = true
        rail.hidesGoToSeries = true
        rail.revealedItemID = revealedEpisodeID
        rail.onSelect = {
            playedEpisodeID = $0.id
            onPlay($0.id, .episode)
        }
        rail.onFocus = { media in
            guard let episode = media.playableItem else { return }
            // Focus coming back to the played episode after the player is not browsing.
            if let lastFocusedEpisodeID, lastFocusedEpisodeID != episode.id {
                hasBrowsedEpisodes = true
            }
            lastFocusedEpisodeID = episode.id
            focusModel.settle {
                contextualEpisodeID = episode.id
                focusedMedia = episode
                Task { await viewModel.loadTrackSelection(for: episode.id) }
            }
        }
        rail.menuExtras = { media in
            guard let episode = media.playableItem else { return [:] }
            return episodeMenuExtras(for: episode)
        }
        return rail
    }

    private func episodeMenuExtras(for episode: MediaItem) -> [MediaMenuSection: [UIMenuElement]] {
        var extras: [MediaMenuSection: [UIMenuElement]] = [.play: [UIAction(
            title: String(localized: "sharePlay.action"),
            image: UIImage(systemName: "shareplay"),
            attributes: sharePlayCoordinator.isActivating ? .disabled : [],
        ) { _ in
            Task { await activateSharePlay(for: episode) }
        }]]
        if viewModel.hasTrackSelection(for: episode.id) {
            extras[.tracks] = viewModel.trackMenuElements(libraryStore: libraryStore)
        }
        extras[.manage] = [UIAction(
            title: String(localized: "media.fileInfo.title"),
            image: UIImage(systemName: "doc.text.magnifyingglass"),
        ) { _ in
            fileInfoMedia = episode
        }]
        return extras
    }

    private struct PageColorsTrigger: Equatable {
        let thumbnails: [String]
        let anchorID: String?
    }

    private var nextEpisodeID: String? {
        viewModel.onDeckItem?.id ?? viewModel.primaryActionItem?.id
    }

    private func updatePageColors() async {
        guard let pageColors, !viewModel.episodes.isEmpty else { return }
        await pageColors.update(
            from: viewModel.episodes, around: nextEpisodeID, isPickedSeason: hasUserSelectedSeason,
            context: MediaCardCell.Context(
                style: DetailPreparer.cardStyle, services: mediaServices, settings: settingsManager,
                scale: displayScale,
            ),
        )
    }

    private struct EpisodePositionTrigger: Equatable {
        let episodeIDs: [String]
        let primaryEpisodeID: String?
        let isNextEpisodeKnown: Bool
    }

    @MainActor
    private func positionOnDeckEpisodeIfNeeded() async {
        // The next episode can be resolved after the episodes are shown. By then the user may already be browsing them,
        // and scrolling away from the focused card would yank the rail back.
        guard !hasHandledInitialEpisodePosition, !hasUserSelectedSeason, !hasBrowsedEpisodes,
              viewModel.isNextEpisodeKnown, !viewModel.episodes.isEmpty
        else { return }
        hasHandledInitialEpisodePosition = true

        guard let primaryEpisodeID = viewModel.primaryActionItem?.id,
              viewModel.episodes.contains(where: { $0.id == primaryEpisodeID }) else { return }

        await Task.yield()

        guard !Task.isCancelled, !hasUserSelectedSeason, !hasBrowsedEpisodes,
              viewModel.primaryActionItem?.id == primaryEpisodeID,
              viewModel.episodes.contains(where: { $0.id == primaryEpisodeID }) else { return }

        revealedEpisodeID = primaryEpisodeID
    }

    private func showEpisode(afterPlaying episodeID: String) async {
        let shown = await viewModel.reloadAfterPlayback(ofListedEpisode: episodeID)
        guard !hasBrowsedEpisodes, !hasUserSelectedSeason else { return }
        if let shown {
            if shown != episodeID {
                revealedEpisodeID = shown
            }
        } else {
            hasHandledInitialEpisodePosition = false
            await positionOnDeckEpisodeIfNeeded()
        }
    }

    private var cardActions: MediaCardActions? {
        mediaCardActions.map { actions in
            MediaCardActions(
                play: { item, fromStart in
                    playedEpisodeID = viewModel.episodes.contains { $0.id == item.id } ? item.id : nil
                    actions.play(item, fromStart)
                },
                showMedia: actions.showMedia,
                showItem: actions.showItem,
            )
        }
    }

    private func handlePlay() {
        playedEpisodeID = nil
        Task {
            guard
                let ratingKey = await viewModel.playbackRatingKey(),
                let playbackType = viewModel.primaryActionType
            else { return }

            if viewModel.shouldPlayPrimaryActionFromStart {
                onPlayFromStart(ratingKey, playbackType)
            } else {
                onPlay(ratingKey, playbackType)
            }
        }
    }

    private func handlePlayFromStart() {
        playedEpisodeID = nil
        Task {
            guard
                let ratingKey = await viewModel.playbackRatingKey(),
                let playbackType = viewModel.primaryActionType
            else { return }
            onPlayFromStart(ratingKey, playbackType)
        }
    }

    private func handleShuffle() {
        playedEpisodeID = nil
        onShuffle(viewModel.media.id, viewModel.media.mediaKind)
    }

    private func activateSharePlay() async {
        guard
            let ratingKey = viewModel.primaryActionRatingKey,
            let playbackType = viewModel.primaryActionType,
            let item = viewModel.primaryActionItem
        else { return }
        await sharePlayCoordinator.activate(
            ratingKey: ratingKey,
            type: playbackType,
            title: item.primaryLabel,
            initialPosition: viewModel.primaryActionInitialPosition,
            server: viewModel.server,
        )
    }

    private func activateSharePlay(for episode: MediaItem) async {
        await sharePlayCoordinator.activate(
            ratingKey: episode.id,
            type: .episode,
            title: episode.primaryLabel,
            initialPosition: episode.isFullyWatched ? 0 : Double(episode.viewOffset ?? 0),
            server: viewModel.server,
        )
    }
}

/// On its own, as the dismiss action changes with every navigation and would update the whole page.
private struct DismissAfterDeletion: ViewModifier {
    @Environment(MediaServices.self) private var mediaServices
    @Environment(\.dismiss) private var dismiss
    let viewModel: MediaDetailViewModel

    func body(content: Content) -> some View {
        content.onChange(of: mediaServices.changeRevision) {
            if viewModel.wasDeleted {
                dismiss()
            }
        }
    }
}

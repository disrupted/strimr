import Observation
import SwiftUI

struct MediaDetailView: View {
    @Environment(MediaServices.self) private var mediaServices
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var coordinator: MainCoordinator
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(SharePlayCoordinator.self) private var sharePlayCoordinator
    @Environment(\.scenePhase) private var scenePhase
    @Environment(MediaFocusModel.self) private var focusModel
    @Environment(\.self) private var environment
    @State var viewModel: MediaDetailViewModel
    @State private var focusedMedia: MediaItem?
    @State private var contextualEpisodeID: String?
    @State private var hasHandledInitialEpisodePosition = false
    @State private var hasUserSelectedSeason = false
    @State private var lastFocusedEpisodeID: String?
    @State private var hasBrowsedEpisodes = false
    @State private var isShowingSubtitleSearch = false
    @State private var fileInfoMedia: MediaItem?
    @State private var expandedSummaryMedia: MediaItem?
    @State private var mediaToAddToPlaylist: MediaItem?
    @State private var manageController = MediaManageController()
    @State private var revealedEpisodeID: String?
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
        self.onPlay = onPlay
        self.onPlayFromStart = onPlayFromStart
        self.onShuffle = onShuffle
        self.onSelectMedia = onSelectMedia
        self.onShowItem = onShowItem
        self.onSelectPerson = onSelectPerson
    }

    var body: some View {
        @Bindable var bindableViewModel = viewModel

        GeometryReader { _ in
            ZStack(alignment: .topLeading) {
                MediaHeroBackgroundView(media: bindableViewModel.media.mediaItem)

                CardRails(
                    rails: rails,
                    header: CardRailsHeader(
                        make: { MediaDetailHeaderController(viewModel: viewModel) },
                        update: { ($0 as? MediaDetailHeaderController)?.model = headerModel },
                    ),
                    onSelect: onSelectMedia,
                )
                // Watched and rating changes from a card menu do not bump the media revision the page follows.
                .environment(\.reloadAfterMediaCardAction) { _ in
                    Task { await viewModel.refreshSilently() }
                }
                .task(id: EpisodePositionTrigger(
                    episodeIDs: viewModel.episodes.map(\.id),
                    primaryEpisodeID: viewModel.primaryActionItem?.id,
                    isLoading: viewModel.isLoading,
                )) {
                    await positionOnDeckEpisodeIfNeeded()
                }
            }
        }
        .mediaManagePresentation(manageController, quickActions: viewModel.quickActions)
        .task {
            await bindableViewModel.loadDetailsIfNeeded()
        }
        .onChange(of: mediaServices.changeRevision) { seenRevision, _ in
            guard !bindableViewModel.wasDeleted else {
                dismiss()
                return
            }
            let changes = mediaServices.changes(since: seenRevision)
            Task { await bindableViewModel.refreshAfterChanges(changes) }
        }
        .themeMusic(for: bindableViewModel.media.mediaItem)
        .taskPresentation(isPresented: $isShowingSubtitleSearch) {
            if let ratingKey = bindableViewModel.trackRatingKey {
                SubtitleSearchView(
                    itemID: ratingKey,
                    titlePlaceholder: bindableViewModel.subtitleSearchTitlePlaceholder,
                    services: mediaServices,
                ) { _ in
                    await bindableViewModel.refreshTrackSelectionAfterSubtitleAttachment()
                }
            }
        }
        .taskPresentation(item: $expandedSummaryMedia, style: .fullScreen) { media in
            DetailSummaryView(media: media, logoPath: media.preferredLogoPath ?? seriesLogoPath)
        }
        .addToPlaylistPresentation(media: $mediaToAddToPlaylist, services: mediaServices)
        .ratingPresentation($bindableViewModel.ratingEditor)
        .taskPresentation(item: $fileInfoMedia) { media in
            MediaFileInfoView(viewModel: bindableViewModel, targetMedia: media)
                .frame(minWidth: 900, idealWidth: 1080, minHeight: 640, idealHeight: 760)
                .presentationDetents([.height(760)])
        }
        .onChange(of: coordinator.isPresentingPlayer) { _, isPresenting in
            guard !isPresenting else { return }
            hasHandledInitialEpisodePosition = false
            revealedEpisodeID = nil
            hasUserSelectedSeason = false
            lastFocusedEpisodeID = nil
            hasBrowsedEpisodes = false
            Task { await bindableViewModel.reloadAfterPlayback() }
        }
        .onChange(of: scenePhase) { _, newValue in
            guard newValue == .active else { return }
            Task { await bindableViewModel.refreshIfNeeded() }
        }
        .onAppear {
            if focusedMedia == nil {
                focusedMedia = bindableViewModel.media.mediaItem
            }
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

    private var contextualEpisode: MediaItem? {
        guard let contextualEpisodeID else { return nil }
        return viewModel.episodes.first(where: { $0.id == contextualEpisodeID })
    }

    private var showsEpisodes: Bool {
        [.show, .season].contains(viewModel.media.type)
    }

    private var heroMedia: MediaItem {
        contextualEpisode ?? focusedMedia ?? viewModel.media.mediaItem
    }

    /// Plex only returns a logo on the series itself, so its episodes and seasons borrow it from the loaded series.
    private var seriesLogoPath: String? {
        (viewModel.parentSeries ?? viewModel.media).mediaItem.logoPath
    }

    /// Badges of the version that would play, once its tracks are loaded for the item the hero shows.
    private var heroBadges: [String]? {
        guard viewModel.activeVersionID(for: heroMedia) != nil else { return nil }
        return viewModel.selectedVersion?.badgeLabels
    }

    private var headerModel: MediaDetailHeaderModel {
        MediaDetailHeaderModel(
            heroMedia: heroMedia,
            seriesLogoPath: seriesLogoPath,
            heroBadges: heroBadges,
            showsEpisodes: showsEpisodes,
            showsSeasons: viewModel.media.type == .show,
            isActivatingSharePlay: sharePlayCoordinator.isActivating,
            environment: environment,
            onPlay: handlePlay,
            onPlayFromStart: handlePlayFromStart,
            onShuffle: handleShuffle,
            onSharePlay: { Task { await activateSharePlay() } },
            onShowFileInfo: { fileInfoMedia = viewModel.media.mediaItem },
            onAddToPlaylist: { mediaToAddToPlaylist = viewModel.media.mediaItem },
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

    private func header(width: CGFloat) -> some View {
        DefaultFocusScope { playFocus in
            VStack(alignment: .leading, spacing: 32) {
                MediaHeroContentView(
                    media: heroMedia,
                    fallbackLogoPath: seriesLogoPath,
                    badges: heroBadges,
                    onExpandSummary: { expandedSummaryMedia = $0 },
                    // A series previews its seasons and episodes, which fill different lines.
                    reservedLines: showsEpisodes ? [.secondaryLabel, .facts, .summary] : [],
                    // The editions found belong to the page's title, not to a focused episode.
                    namesStandardEdition: !viewModel.otherEditions.isEmpty
                        && heroMedia.id == viewModel.media.id,
                    userRating: { viewModel.userRating(for: $0) },
                )
                .frame(maxWidth: width * 0.60, alignment: .leading)

                buttonsRow(playFocus: playFocus)

                DetailTrackPickers(
                    viewModel: viewModel,
                    onSearchSubtitles: { isShowingSubtitleSearch = true },
                )

                if let trackSelectionErrorMessage = viewModel.trackSelectionErrorMessage {
                    Label(trackSelectionErrorMessage, systemImage: "exclamationmark.octagon.fill")
                        .foregroundStyle(.red)
                }

                // A season page lists its own episodes only.
                if viewModel.media.type == .show {
                    seasonSelector
                }
            }
            .padding(.bottom, 28)
        }
    }

    private var rails: [CardRail] {
        var rails: [CardRail] = []
        if showsEpisodes {
            rails.append(episodesRail)
        }
        if viewModel.isLoading || !viewModel.cast.isEmpty {
            var cast = CardRail(id: "cast", title: String(localized: "media.detail.cast.title"), items: [])
            cast.shape = .round
            cast.people = viewModel.cast
            cast.onSelectPerson = onSelectPerson
            cast.placeholders = 8
            cast.showsDivider = true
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
            extras.showsDivider = true
            rails.append(extras)
        }
        if viewModel.relatedHubs.isEmpty || viewModel.relatedHubsErrorMessage != nil {
            var status = CardRail(id: "related", title: "", items: [])
            status.showsDivider = true
            status.message = if let error = viewModel.relatedHubsErrorMessage {
                CardRailMessage(text: error, isError: true)
            } else if viewModel.isLoadingRelatedHubs {
                CardRailMessage(text: String(localized: "media.detail.loadingRelated"), isLoading: true)
            } else {
                CardRailMessage(text: String(localized: "media.detail.noRelated"))
            }
            rails.append(status)
        } else {
            for (index, hub) in viewModel.relatedHubs.enumerated() {
                var rail = CardRail(id: "hub-\(hub.id)", title: hub.title, items: hub.items)
                rail.showsDivider = index == 0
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
        rail.onSelect = { onPlay($0.id, .episode) }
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
        rail.menuElements = { media in
            guard let episode = media.playableItem else { return [] }
            return episodeMenuElements(for: episode)
        }
        return rail
    }

    private func episodeMenuElements(for episode: MediaItem) -> [UIMenuElement] {
        var elements: [UIMenuElement] = [UIAction(
            title: String(localized: "sharePlay.action"),
            image: UIImage(systemName: "shareplay"),
            attributes: sharePlayCoordinator.isActivating ? .disabled : [],
        ) { _ in
            Task { await activateSharePlay(for: episode) }
        }]
        if viewModel.hasTrackSelection(for: episode.id) {
            elements.append(UIMenu(options: .displayInline, children: viewModel.trackMenuElements()))
        }
        elements.append(UIAction(
            title: String(localized: "media.fileInfo.title"),
            image: UIImage(systemName: "doc.text.magnifyingglass"),
        ) { _ in
            fileInfoMedia = episode
        })
        return elements
    }

    private func playButton(focus: FocusState<Bool>.Binding) -> some View {
        Button(action: handlePlay) {
            HStack(spacing: 12) {
                PlayProgressIcon(progress: viewModel.primaryActionProgress)
                Text(viewModel.primaryActionCompactTitle)
                    .lineLimit(1)
                    .layoutPriority(1)
                if let remainingTime = viewModel.primaryActionRemainingTime {
                    Text(verbatim: "· \(remainingTime)")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .font(.facts.weight(.semibold))
            .padding(.horizontal, 12)
        }
        .actionButtonStyle(.hero)
        // Kept enabled while a series resolves its next episode, so the initial focus can land on it.
        .focused(focus)
    }

    private func buttonsRow(playFocus: FocusState<Bool>.Binding) -> some View {
        HStack(spacing: 16) {
            playButton(focus: playFocus)

            if viewModel.shouldShowPlayFromStartButton {
                playFromStartButton
            }

            ReachableCopyPlayButton(viewModel: viewModel, presenter: coordinator)

            watchStatusButton

            if viewModel.shouldShowFavoriteButton {
                favoriteButton
            }

            if viewModel.canRate {
                rateButton
            }

            moreActionsMenu
        }
        // Full width so moving up from the right side of a rail below still lands on an action.
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
    }

    private var playFromStartButton: some View {
        Button(action: handlePlayFromStart) {
            DetailRoundIcon(systemImage: "arrow.counterclockwise")
        }
        .detailRoundButtonStyle()
        .accessibilityLabel(Text("media.detail.playFromStart"))
    }

    private var watchStatusButton: some View {
        Button {
            Task {
                if viewModel.shouldShowBothWatchActions {
                    await viewModel.markWatched()
                } else {
                    await viewModel.toggleWatchStatus()
                }
            }
        } label: {
            DetailRoundIcon(systemImage: viewModel.watchActionIcon, isLoading: viewModel.isUpdatingWatchStatus)
        }
        .detailRoundButtonStyle()
        .disabled(viewModel.isLoading || viewModel.isUpdatingWatchStatus)
        .accessibilityLabel(Text(
            viewModel.shouldShowBothWatchActions
                ? String(localized: "media.detail.watchAction.markWatched")
                : viewModel.watchActionTitle,
        ))
    }

    private var favoriteButton: some View {
        Button {
            Task { await viewModel.toggleFavoriteStatus() }
        } label: {
            DetailRoundIcon(
                systemImage: viewModel.favoriteActionIcon,
                isLoading: viewModel.isLoadingFavoriteStatus || viewModel.isUpdatingFavoriteStatus,
            )
        }
        .detailRoundButtonStyle()
        .disabled(viewModel.isLoading || viewModel.isLoadingFavoriteStatus || viewModel.isUpdatingFavoriteStatus)
        .accessibilityLabel(Text(viewModel.favoriteActionTitle))
    }

    private var rateButton: some View {
        Button {
            viewModel.beginRating()
        } label: {
            DetailRoundIcon(systemImage: viewModel.userRating == nil ? "star" : "star.fill")
        }
        .detailRoundButtonStyle()
        .disabled(viewModel.isLoading)
        .accessibilityLabel(Text("media.detail.action.rate"))
        .accessibilityValue(Text(verbatim: UserRating.accessibilityValue(viewModel.userRating?.value ?? 0)))
    }

    private var shouldShowShuffleAction: Bool {
        [.show, .season].contains(viewModel.media.type)
    }

    private var isPerformingMenuAction: Bool {
        sharePlayCoordinator.isActivating
            || viewModel.isUpdatingWatchStatus
            || viewModel.isUpdatingWatchlistStatus
            || manageController.isPerforming
    }

    private var moreActionsMenu: some View {
        Menu {
            if shouldShowShuffleAction {
                Button(action: handleShuffle) {
                    Label("common.actions.shuffle", systemImage: "shuffle")
                }
            }

            if viewModel.canSharePlay {
                Button {
                    Task { await activateSharePlay() }
                } label: {
                    if sharePlayCoordinator.isActivating {
                        Label {
                            Text("sharePlay.action")
                        } icon: {
                            ProgressView()
                        }
                    } else {
                        Label("sharePlay.action", systemImage: "shareplay")
                    }
                }
                .disabled(sharePlayCoordinator.isActivating)
            }

            // The round button marks an in-progress item watched; clearing its progress only lives here.
            if viewModel.shouldShowBothWatchActions {
                Button {
                    Task { await viewModel.markUnwatched() }
                } label: {
                    Label("media.detail.watchAction.markUnwatched", systemImage: "checkmark.circle.fill")
                }
                .disabled(viewModel.isLoading || viewModel.isUpdatingWatchStatus)
            }

            ForEach(viewModel.watchlistOptions) { option in
                Button {
                    Task { await viewModel.toggleWatchlist(option) }
                } label: {
                    if option.isUpdating {
                        Label {
                            Text(option.title)
                        } icon: {
                            ProgressView()
                        }
                    } else {
                        Label(option.title, systemImage: option.systemImage)
                    }
                }
                .disabled(viewModel.isLoading || option.isUpdating)
            }

            if AddToPlaylistViewModel.canAdd(viewModel.media.mediaItem) {
                Button {
                    mediaToAddToPlaylist = viewModel.media.mediaItem
                } label: {
                    Label("playlist.add.menuTitle", systemImage: "text.badge.plus")
                }
            }

            if viewModel.canShowFileInfo || viewModel.canManageMedia {
                Divider()
            }

            if viewModel.canShowFileInfo {
                Button {
                    fileInfoMedia = viewModel.media.mediaItem
                } label: {
                    Label("media.fileInfo.title", systemImage: "doc.text.magnifyingglass")
                }
            }

            if viewModel.canManageMedia {
                MediaManageMenu(
                    item: viewModel.media.mediaItem,
                    quickActions: viewModel.quickActions,
                    controller: manageController,
                )
            }

            if !viewModel.listsCopiesWithVersions {
                MediaCopiesMenuItems(viewModel: viewModel)
            }
        } label: {
            DetailRoundIcon(systemImage: "ellipsis", isLoading: isPerformingMenuAction)
        }
        .detailRoundButtonStyle()
        .menuIndicator(.hidden)
        .accessibilityLabel(Text("common.actions.more"))
        .mediaManagePresentation(manageController, quickActions: viewModel.quickActions)
    }

    @ViewBuilder
    private var seasonSelector: some View {
        if let error = viewModel.seasonsErrorMessage {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        } else if viewModel.isLoadingSeasons || viewModel.isLoading, viewModel.seasons.isEmpty {
            HStack(spacing: 8) {
                ProgressView()
                Text("media.detail.loadingSeasons")
                    .foregroundStyle(.secondary)
            }
        } else if viewModel.seasons.isEmpty {
            Text("media.detail.noSeasons")
                .foregroundStyle(.secondary)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: LayoutMetrics.chipSpacing) {
                    ForEach(viewModel.seasons) { season in
                        SeasonPillButton(
                            title: season.title,
                            progress: settingsManager.interface.showsWatchStatusBadges
                                ? season.startedSeasonProgress
                                : nil,
                            isSelected: season.id == viewModel.selectedSeasonId,
                            onSelect: {
                                if season.id != viewModel.selectedSeasonId {
                                    hasUserSelectedSeason = true
                                }
                                Task { await viewModel.selectSeason(id: season.id) }
                            },
                            onFocus: {
                                focusModel.settle { focusedMedia = season }
                            },
                            onBlur: {
                                focusModel.settle {
                                    if focusedMedia?.id == season.id {
                                        focusedMedia = nil
                                    }
                                }
                            },
                        )
                        .mediaCardContextMenu(.playable(season))
                    }
                }
                .padding(.vertical, 4)
            }
            .environment(\.mediaCardHidesGoToSeries, true)
            .focusSection()
        }
    }

    private struct EpisodePositionTrigger: Equatable {
        let episodeIDs: [String]
        let primaryEpisodeID: String?
        let isLoading: Bool
    }

    @MainActor
    private func positionOnDeckEpisodeIfNeeded() async {
        // Waits for the whole load, since the next episode is resolved after the episodes are shown. By then the user
        // may already be browsing the episodes, and scrolling away from the focused card would yank the rail back.
        guard !hasHandledInitialEpisodePosition, !hasUserSelectedSeason, !hasBrowsedEpisodes, !viewModel.isLoading,
              !viewModel.episodes.isEmpty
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

    private func handlePlay() {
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
        Task {
            guard
                let ratingKey = await viewModel.playbackRatingKey(),
                let playbackType = viewModel.primaryActionType
            else { return }
            onPlayFromStart(ratingKey, playbackType)
        }
    }

    private func handleShuffle() {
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

/// A focus state of the page does not reach into the hosted header.
private struct DefaultFocusScope<Content: View>: View {
    @FocusState private var isFocused: Bool
    @ViewBuilder let content: (FocusState<Bool>.Binding) -> Content

    var body: some View {
        content($isFocused)
            .defaultFocus($isFocused, true)
    }
}

/// Same footprint as an episode card, so switching seasons does not change the page height.
struct EpisodeSkeletonCard: View {
    let width: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            RoundedRectangle(cornerRadius: MediaArtworkMetrics.compactCornerRadius, style: .continuous)
                .fill(.surfaceSubtle)
                .frame(width: width, height: width * 9 / 16)
            VStack(alignment: .leading, spacing: 4) {
                SkeletonLine(font: .cardTitle, fraction: 0.7)
                SkeletonLine(font: .cardMetadata, fraction: 0.25)
            }
        }
        .frame(width: width, alignment: .leading)
    }
}

/// Icon of a round button beside Play. A fixed box keeps every circle the same size, a little shorter than Play,
/// whatever the glyph's own height.
private struct DetailRoundIcon: View {
    let systemImage: String
    var isLoading = false

    var body: some View {
        ZStack {
            Image(systemName: systemImage)
                .font(.system(size: 22, weight: .semibold))
                .opacity(isLoading ? 0 : 1)
            if isLoading {
                ProgressView()
                    .scaleEffect(0.5)
            }
        }
        .frame(width: 28, height: 28)
    }
}

private extension View {
    /// Round icon button beside Play; the system bordered style keeps the native tvOS focus lift.
    func detailRoundButtonStyle() -> some View {
        buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .controlSize(.regular)
    }
}

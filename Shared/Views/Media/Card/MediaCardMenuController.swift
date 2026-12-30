import Observation
import SwiftUI

/// What a card menu takes from the place its card is shown in.
struct MediaCardMenuEnvironment {
    var actions: MediaCardActions?
    var exploreRegistry: ExploreSourceRegistry?
    var offersDetails = false
    var isInContinueWatching = false
    var hidesGoToSeries = false
    var hidesFavorites = false
    var reload: ((MediaItem) -> Void)?
    var reloadAfterPlaylistChange: ((ServerIdentity) -> Void)?
    var hideFromContinueWatching: ((MediaItem) -> () -> Void)?
    var canDownload: (MediaItem, MediaServices) -> Bool = { _, _ in false }
    var download: (MediaItem, MediaServices) async -> Void = { _, _ in }
}

extension MediaCardMenuEnvironment {
    init(_ environment: EnvironmentValues) {
        actions = environment.mediaCardActions
        exploreRegistry = environment[ExploreSourceRegistry.self]
        offersDetails = environment.mediaCardOffersDetails
        isInContinueWatching = environment.mediaCardIsInContinueWatching
        hidesGoToSeries = environment.mediaCardHidesGoToSeries
        hidesFavorites = environment[SettingsManager.self]?.interface.offersFavorites == false
        reload = environment.reloadAfterMediaCardAction
        reloadAfterPlaylistChange = environment.reloadAfterPlaylistChange
        hideFromContinueWatching = environment.hideFromContinueWatching
    }
}

enum MediaCardMenuEntry: Hashable {
    case action(MediaQuickAction)
    case watchlist
}

/// Builds the entries of a card menu, runs them and holds what they present. One instance serves one SwiftUI card, or
/// every card of a UIKit screen, which then presents for the card whose menu was used last.
@MainActor
@Observable
final class MediaCardMenuController {
    struct PlaylistTarget {
        let playlist: PlaylistMediaItem
        let services: MediaServices
    }

    private(set) var isPerforming = false
    var failure: Toast?
    private(set) var successCount = 0
    var mediaToAddToPlaylist: MediaItem?
    var ratingEditor: RatingEditor?
    var watchlistChoices: [ExploreWatchlistOption]?
    var isRenamingPlaylist = false
    var isConfirmingPlaylistDeletion = false
    let manage = MediaManageController()
    /// The item and server the presentations of a shared controller work on.
    private(set) var presentedItem: MediaItem?
    private(set) var presentedServices: MediaServices?
    private(set) var presentedPlaylist: PlaylistTarget?

    static func isOnline(_ services: MediaServices) -> Bool {
        #if os(tvOS)
            true
        #else
            !OfflineCoordinator.shared.isUnreachable(services.identity)
        #endif
    }

    static func managesPlaylist(_ media: MediaDisplayItem, services: MediaServices?) -> PlaylistTarget? {
        guard case let .playlist(playlist) = media, !playlist.isSmart, let services, isOnline(services) else {
            return nil
        }
        return PlaylistTarget(playlist: playlist, services: services)
    }

    // MARK: Entries

    func entries(
        for item: MediaItem,
        services: MediaServices,
        in environment: MediaCardMenuEnvironment,
    ) -> [MediaCardMenuEntry] {
        let isOnline = Self.isOnline(services)
        var entries = MediaQuickActions(services: services).menuActions(
            for: item,
            canDownload: environment.canDownload(item, services),
            canAddToPlaylist: isOnline,
            offersDetails: environment.offersDetails,
            offersItemDetails: Self.offersItemDetails,
            isInContinueWatching: environment.isInContinueWatching && isOnline,
            canManage: isOnline,
        )
        .filter { ($0 != .rate || isOnline) && ($0 != .goToSeries || !environment.hidesGoToSeries) }
        .filter { ![.addFavorite, .removeFavorite].contains($0) || !environment.hidesFavorites }
        .map(MediaCardMenuEntry.action)

        if ExploreItemKind(mediaKind: item.type) != nil,
           environment.exploreRegistry?.watchlistSources.isEmpty == false,
           isOnline
        {
            let index = entries.lastIndex {
                [.addFavorite, .removeFavorite, .markWatched, .markUnwatched].map(MediaCardMenuEntry.action)
                    .contains($0)
            }
            entries.insert(.watchlist, at: index.map { $0 + 1 } ?? entries.endIndex)
        }
        return entries
    }

    /// tvOS opens episodes and seasons on their series page, so their own page is only reached from the menu.
    private static var offersItemDetails: Bool {
        #if os(tvOS)
            true
        #else
            false
        #endif
    }

    // MARK: Actions

    func perform(
        _ entry: MediaCardMenuEntry,
        on item: MediaItem,
        services: MediaServices,
        in environment: MediaCardMenuEnvironment,
    ) {
        presentedItem = item
        presentedServices = services
        switch entry {
        case .watchlist:
            chooseWatchlist(for: item, services: services, in: environment)
        case let .action(action):
            perform(action, on: item, services: services, in: environment)
        }
    }

    private func perform(
        _ action: MediaQuickAction,
        on item: MediaItem,
        services: MediaServices,
        in environment: MediaCardMenuEnvironment,
    ) {
        let quickActions = MediaQuickActions(services: services)
        let actions = environment.actions
        let reload = environment.reload
        switch action {
        case .showDetails:
            actions?.showItem(item)
        case .play, .resume:
            actions?.play(item, false)
        case .playFromStart:
            actions?.play(item, true)
        case .markWatched, .markUnwatched:
            run(failureTitle: "media.detail.watchAction.error.title", for: item, reload: reload) {
                await quickActions.setPlayed(action == .markWatched, for: item)
            }
        case .addFavorite, .removeFavorite:
            run(failureTitle: "media.detail.favorite.error.title", for: item, reload: reload) {
                await quickActions.setFavorite(action == .addFavorite, for: item)
            }
        case .rate:
            rate(item, quickActions: quickActions, reload: reload)
        case .goToSeries:
            show(id: item.type == .season ? item.parentRatingKey : item.grandparentRatingKey, services) {
                actions?.showMedia($0)
            }
        case .goToSeason:
            show(id: item.parentRatingKey, services) { actions?.showItem($0) }
        case .addToPlaylist:
            mediaToAddToPlaylist = item
        case .download:
            download(item, services: services, in: environment)
        case .removeFromContinueWatching:
            run(
                failureTitle: "media.quickActions.removeFromContinueWatching.error.title",
                for: item,
                reload: reload,
                change: environment.hideFromContinueWatching,
            ) {
                await quickActions.removeFromContinueWatching(item)
            }
        case .manage:
            manage.dialogMedia = item
        case .refreshMetadata, .analyze, .editArtwork, .editMetadata, .advancedSettings, .fixMatch, .identify,
             .unmatch, .delete:
            break
        }
    }

    /// The server applies the update after answering, so the page holding the card reloads once it had time to.
    static func reloadAfterServerUpdate(_ item: MediaItem, reload: ((MediaItem) -> Void)?) {
        guard let reload else { return }
        Task {
            try? await Task.sleep(for: MediaServices.serverUpdateDelay)
            reload(item)
        }
    }

    /// One action at a time per controller: a request made while another runs is ignored. `change` shows the result
    /// before the server answers and returns how to undo it.
    private func run(
        failureTitle: String.LocalizationValue,
        for item: MediaItem,
        reload: ((MediaItem) -> Void)?,
        change: ((MediaItem) -> () -> Void)? = nil,
        _ operation: @escaping () async -> MediaQuickActions.Outcome,
    ) {
        guard !isPerforming else { return }
        isPerforming = true
        let undo = change?(item)
        Task {
            let outcome = await operation()
            isPerforming = false
            switch outcome {
            case .succeeded:
                successCount += 1
                reload?(item)
            case let .failed(message):
                undo?()
                failure = Toast(style: .failure, title: String(localized: failureTitle), message: message)
            case .cancelled:
                break
            }
        }
    }

    /// The card shows no rating, so the control alone shows each change; the page holding the card reloads after it.
    private func rate(_ item: MediaItem, quickActions: MediaQuickActions, reload: ((MediaItem) -> Void)?) {
        ratingEditor = RatingEditor(item: item, rating: item.watchState.userRating) { [weak self] rating in
            switch await quickActions.setRating(rating, for: item) {
            case .succeeded:
                self?.successCount += 1
                reload?(item)
                return true
            case .failed:
                self?.failure = Toast(
                    style: .failure,
                    title: String(localized: "media.rating.error.title"),
                    message: String(localized: "media.rating.error.message"),
                )
                return false
            case .cancelled:
                return false
            }
        }
    }

    private func show(id: String?, _ services: MediaServices, _ open: @escaping (MediaItem) -> Void) {
        guard let id, !isPerforming else { return }
        isPerforming = true
        Task {
            defer { isPerforming = false }
            do {
                try await open(services.detail.mediaItem(id: id))
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                ErrorReporter.capture(error)
            }
        }
    }

    private func download(_ item: MediaItem, services: MediaServices, in environment: MediaCardMenuEnvironment) {
        guard !isPerforming else { return }
        isPerforming = true
        Task {
            await environment.download(item, services)
            isPerforming = false
            successCount += 1
        }
    }

    // MARK: Watchlist

    /// The watchlists that can hold the title are only resolved once the entry is picked. Even a single one is
    /// offered as "Add" or "Remove", so the entry never removes a title without saying so; one whose state could not
    /// be read is left out.
    private func chooseWatchlist(
        for item: MediaItem,
        services: MediaServices,
        in environment: MediaCardMenuEnvironment,
    ) {
        guard let exploreRegistry = environment.exploreRegistry, !isPerforming else { return }
        isPerforming = true
        Task {
            let options = await exploreRegistry.watchlistOptions(for: item, services: services)
            isPerforming = false
            let known = options.filter { $0.watchlist.contains($0.target) != nil }
            if !known.isEmpty {
                watchlistChoices = known
            } else if options.isEmpty {
                failure = Toast(style: .failure, title: String(localized: "explore.watchlist.noMatch"))
            } else {
                failure = Toast(
                    style: .failure,
                    title: String(localized: "explore.watchlist.error.title"),
                    message: String(localized: "explore.watchlist.error.generic"),
                )
            }
        }
    }

    func toggle(_ option: ExploreWatchlistOption) {
        guard !isPerforming else { return }
        isPerforming = true
        let wasOnWatchlist = option.isOnWatchlist
        Task {
            defer { isPerforming = false }
            do {
                try await option.watchlist.set(!wasOnWatchlist, target: option.target)
                successCount += 1
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                if !error.isTrackerTransient {
                    ErrorReporter.capture(error)
                }
                failure = Toast(
                    style: .failure,
                    title: String(localized: "explore.watchlist.error.title"),
                    message: ExploreDetailViewModel.message(for: error),
                )
            }
        }
    }

    // MARK: Playlists

    /// Makes the presentations and feedback of a shared controller follow this item, for actions run outside `perform`.
    func present(_ item: MediaItem, services: MediaServices) {
        presentedItem = item
        presentedServices = services
    }

    func present(_ target: PlaylistTarget) {
        presentedPlaylist = target
    }

    func renamePlaylist(_ target: PlaylistTarget) {
        presentedPlaylist = target
        isRenamingPlaylist = true
    }

    func confirmPlaylistDeletion(_ target: PlaylistTarget) {
        presentedPlaylist = target
        isConfirmingPlaylistDeletion = true
    }

    func rename(_ target: PlaylistTarget, to title: String, reload: ((ServerIdentity) -> Void)?) {
        changePlaylist(failureTitle: "playlist.error.rename", services: target.services, reload: reload) {
            try await target.services.playlists.rename(playlistID: target.playlist.id, to: title)
        }
    }

    func delete(_ target: PlaylistTarget, reload: ((ServerIdentity) -> Void)?) {
        changePlaylist(failureTitle: "playlist.error.delete", services: target.services, reload: reload) {
            try await target.services.playlists.delete(playlistID: target.playlist.id)
        }
    }

    private func changePlaylist(
        failureTitle: String.LocalizationValue,
        services: MediaServices,
        reload: ((ServerIdentity) -> Void)?,
        _ operation: @escaping () async throws -> Void,
    ) {
        guard !isPerforming else { return }
        isPerforming = true
        Task {
            defer { isPerforming = false }
            do {
                try await operation()
                services.notePlaylistsChanged()
                reload?(services.identity)
                successCount += 1
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                ErrorReporter.capture(error)
                failure = Toast(
                    style: .failure,
                    title: String(localized: failureTitle),
                    message: error.localizedDescription,
                )
            }
        }
    }
}

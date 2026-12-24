import Observation
import UIKit

/// The colours of one show's page: its background's on top, those of the episodes it lists below.
@Observable
final class ShowPageColors {
    private static let quickFade: TimeInterval = 0.7
    private static let lateFade: TimeInterval = 2

    private(set) var background: ArtworkFingerprint?
    private(set) var episodes: ArtworkFingerprint?
    /// How long the latest change takes on screen.
    private(set) var fade = quickFade
    /// Counts the changes after the page opened, each of which redraws the backdrop.
    private(set) var changes = 0
    @ObservationIgnored private let showID: String
    /// Of the episode the page was opened from; none when it was opened from the show itself.
    @ObservationIgnored private let openedSeasonID: String?

    init?(media: MediaItem) {
        guard let showID = media.showID else { return nil }
        self.showID = showID
        openedSeasonID = media.type == .episode ? media.parentRatingKey : nil
    }

    var palette: BackdropPalette? {
        background.map { BackdropPalette(background: $0, episodes: episodes) }
    }

    func open(with background: ArtworkFingerprint, services: MediaServices) {
        guard self.background == nil else { return }
        episodes = FingerprintStore.shared.episodes(ofPage: ShowColorPreparer.page(
            showID: showID, seasonID: openedSeasonID, services: services,
        ))
        self.background = background
    }

    /// The page keeps the colours it opened with, unless its thumbnails came late or another season is picked.
    func update(from list: [MediaItem], around anchorID: String?, isPickedSeason: Bool, context: MediaCardCell.Context)
        async
    {
        let found = await ShowColorPreparer.learn(
            list, around: anchorID, showID: showID,
            isDefaultSeason: !isPickedSeason && openedSeasonID == nil, context: context,
        )
        guard !Task.isCancelled, let found, found != episodes, background != nil, isPickedSeason || episodes == nil
        else { return }
        fade = isPickedSeason ? Self.quickFade : Self.lateFade
        episodes = found
        changes += 1
    }
}

/// Finds a show's colours while its card has focus, so its page opens with them.
final class ShowColorPreparer {
    static let shared = ShowColorPreparer()
    private static let shownEpisodes = 4
    /// Only a card the focus rests on is worth the requests.
    private static let restDelay: Duration = .milliseconds(350)

    private var task: Task<Void, Never>?

    static func page(showID: String, seasonID: String?, services: MediaServices) -> String {
        [services.identity.id, showID, seasonID].compactMap(\.self).joined(separator: "|")
    }

    func cardFocused(_ media: MediaDisplayItem?, context: MediaCardCell.Context?) {
        task?.cancel()
        guard let item = media?.playableItem, let showID = item.showID, let context, let services = context.services
        else { return }
        task = Task {
            try? await Task.sleep(for: Self.restDelay)
            guard !Task.isCancelled else { return }
            let store = FingerprintStore.shared
            await store.waitUntilLoaded()
            let seasonID = item.type == .episode ? item.parentRatingKey : nil
            let page = Self.page(showID: showID, seasonID: seasonID, services: services)
            guard store.episodes(ofPage: page) == nil,
                  let (episodes, anchorID) = try? await Self.episodes(for: item, showID: showID, services: services)
            else { return }
            await Self.learn(
                episodes, around: anchorID, showID: showID, isDefaultSeason: seasonID == nil,
                context: MediaCardCell.Context(
                    style: Self.cardStyle, services: services, settings: context.settings, scale: context.scale,
                ),
            )
        }
    }

    static let cardStyle = MediaCardCell.Style(shape: .episode, cardWidth: CardRailsController.episodeWidth)

    private static func episodes(
        for item: MediaItem, showID: String, services: MediaServices,
    ) async throws -> ([MediaItem], String?) {
        if item.type == .episode, let seasonID = item.parentRatingKey {
            let season = try await services.detail.mediaItem(id: seasonID)
            return try await (services.detail.episodes(for: season, seriesID: showID), item.id)
        }
        let series = item.type == .series ? item : try await services.detail.mediaItem(id: showID)
        let content = try await services.detail.details(for: series)
        let seasonID = MediaDetailViewModel.preferredSeasonID(
            in: content.seasons, selected: nil, onDeck: content.onDeck, prefersOnDeckSeason: false,
        )
        guard let season = content.seasons.first(where: { $0.id == seasonID }) else { return ([], nil) }
        return try await (services.detail.episodes(for: season, seriesID: showID), content.onDeck?.id)
    }

    /// Reads the thumbnails the page shows when it opens, in the size its cards use.
    @discardableResult
    static func learn(
        _ episodes: [MediaItem],
        around anchorID: String?,
        showID: String,
        isDefaultSeason: Bool,
        context: MediaCardCell.Context,
    ) async -> ArtworkFingerprint? {
        guard let services = context.services else { return nil }
        let store = FingerprintStore.shared
        let anchor = anchorID.flatMap { id in episodes.firstIndex { $0.id == id } } ?? 0
        let start = max(0, min(anchor, episodes.count - shownEpisodes))
        let level = context.settings?.interface.spoilerProtection ?? .off
        let paths = episodes.dropFirst(start).prefix(shownEpisodes).compactMap { episode in
            episode.isSpoilerProtected(at: level)
                ? episode.spoilerProtectedArtworkPath(at: level)
                : episode.thumbPath ?? episode.parentThumbPath ?? episode.grandparentThumbPath
        }
        let loads = paths.map { path in
            let key = FingerprintStore.key(server: services.identity, path: path)
            return (key, Task {
                await store.fingerprint(key) { await MediaCardCell.image(path: path, context: context) }
            })
        }
        var found: [(key: String, fingerprint: ArtworkFingerprint)] = []
        for (key, load) in loads {
            guard let fingerprint = await load.value else { continue }
            found.append((key, fingerprint))
        }
        guard !found.isEmpty else { return nil }
        if found.count == paths.count {
            let keys = found.map(\.key)
            if let seasonID = episodes.first?.parentRatingKey {
                store.setEpisodes(keys, ofPage: page(showID: showID, seasonID: seasonID, services: services))
            }
            if isDefaultSeason {
                store.setEpisodes(keys, ofPage: page(showID: showID, seasonID: nil, services: services))
            }
        }
        return ArtworkFingerprint(sum: found.map(\.fingerprint))
    }
}

private extension MediaItem {
    var showID: String? {
        switch type {
        case .series: id
        case .season, .episode: metadataRatingKey
        default: nil
        }
    }
}

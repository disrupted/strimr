import UIKit

/// Loads a film or show and its artwork while its card has focus, so its page opens with everything in place.
final class DetailPreparer {
    private final class Preparation {
        let load: Task<PreparedDetails?, Never>
        /// Set once the load is done.
        var details: PreparedDetails?
        private let page: String
        private let changes: MediaChangeRevision
        private let homeContent: Int
        private let start = ContinuousClock.now

        init(page: String, services: MediaServices, load: Task<PreparedDetails?, Never>) {
            self.page = page
            self.load = load
            changes = services.changeRevision
            homeContent = services.homeContentRevision
        }

        func suits(page: String, services: MediaServices) -> Bool {
            page == self.page && changes == services.changeRevision && homeContent == services.homeContentRevision
                && ContinuousClock.now - start < DetailPreparer.maximumAge
        }
    }

    static let shared = DetailPreparer()
    static let cardStyle = MediaCardCell.Style(shape: .episode, cardWidth: CardRailsController.episodeWidth)
    private static let castStyle = MediaCardCell.Style(shape: .round, cardWidth: LayoutMetrics.castCardWidth.rounded())
    private static let shownEpisodes = 4
    private static let shownCast = 8
    /// Only a card the focus rests on is worth the requests.
    private static let restDelay: Duration = .milliseconds(350)
    private static let maximumAge: Duration = .seconds(90)

    private var task: Task<Void, Never>?
    private var preparation: Preparation?

    static func page(showID: String, seasonID: String?, services: MediaServices) -> String {
        [services.identity.id, showID, seasonID].compactMap(\.self).joined(separator: "|")
    }

    func cardFocused(_ media: MediaDisplayItem?, context: MediaCardCell.Context?) {
        task?.cancel()
        preparation?.load.cancel()
        preparation = nil
        guard let item = media?.playableItem, let context, let services = context.services else { return }
        let cards = MediaCardCell.Context(
            style: Self.cardStyle, services: services, settings: context.settings, scale: context.scale,
        )
        task = Task {
            try? await Task.sleep(for: Self.restDelay)
            guard !Task.isCancelled else { return }
            switch item.type {
            case .movie, .series:
                guard let details = await prepare(item, services: services), !Task.isCancelled else { return }
                await Self.preloadArtwork(of: details, context: cards)
                guard let showID = item.showID else { return }
                await Self.learn(
                    details.episodes, around: details.content.onDeck?.id, showID: showID, isDefaultSeason: true,
                    context: cards,
                )
            default:
                guard let showID = item.showID else { return }
                await learnColors(from: item, showID: showID, services: services, context: cards)
            }
        }
    }

    /// What is ready for the film or show, so its page can be built with it.
    func ready(mediaID: String, services: MediaServices) -> PreparedDetails? {
        guard let preparation,
              preparation.suits(page: Self.page(showID: mediaID, seasonID: nil, services: services), services: services)
        else { return nil }
        return preparation.details
    }

    /// Hands out what was prepared once: the next visit to the card loads it again.
    func take(mediaID: String, services: MediaServices) async -> PreparedDetails? {
        guard let preparation else {
            // The page opened before the preparation began, which would only repeat the page's requests.
            task?.cancel()
            return nil
        }
        guard preparation.suits(page: Self.page(showID: mediaID, seasonID: nil, services: services), services: services)
        else { return nil }
        self.preparation = nil
        return await preparation.load.value
    }

    private func prepare(_ media: MediaItem, services: MediaServices) async -> PreparedDetails? {
        let load = Task { try? await PreparedDetails.load(media, services: services) }
        let preparation = Preparation(
            page: Self.page(showID: media.id, seasonID: nil, services: services), services: services, load: load,
        )
        self.preparation = preparation
        preparation.details = await load.value
        return preparation.details
    }

    private func learnColors(
        from item: MediaItem, showID: String, services: MediaServices, context: MediaCardCell.Context,
    ) async {
        let store = FingerprintStore.shared
        await store.waitUntilLoaded()
        let seasonID = item.type == .episode ? item.parentRatingKey : nil
        guard store.episodes(ofPage: Self.page(showID: showID, seasonID: seasonID, services: services)) == nil
        else { return }
        if let seasonID {
            guard let season = try? await services.detail.mediaItem(id: seasonID),
                  let episodes = try? await services.detail.episodes(for: season, seriesID: showID)
            else { return }
            await Self.learn(
                episodes, around: item.id, showID: showID, isDefaultSeason: false, context: context,
            )
        } else {
            guard let series = try? await services.detail.mediaItem(id: showID),
                  let show = try? await PreparedDetails.load(series, services: services)
            else { return }
            await Self.learn(
                show.episodes, around: show.content.onDeck?.id, showID: showID, isDefaultSeason: true,
                context: context,
            )
        }
    }

    private static func openingThumbnails(
        of episodes: [MediaItem], around anchorID: String?, context: MediaCardCell.Context,
    ) -> [String] {
        let anchor = anchorID.flatMap { id in episodes.firstIndex { $0.id == id } } ?? 0
        let start = max(0, min(anchor, episodes.count - shownEpisodes))
        let level = context.settings?.interface.spoilerProtection ?? .off
        return episodes.dropFirst(start).prefix(shownEpisodes).compactMap { episode in
            episode.isSpoilerProtected(at: level)
                ? episode.spoilerProtectedArtworkPath(at: level)
                : episode.thumbPath ?? episode.parentThumbPath ?? episode.grandparentThumbPath
        }
    }

    private static func preloadArtwork(of details: PreparedDetails, context: MediaCardCell.Context) async {
        guard let services = context.services else { return }
        let media = details.content.media
        let backdrop = HeroArtwork(
            media: media, spoilerProtection: context.settings?.interface.spoilerProtection ?? .off,
        )
        let thumbnails = openingThumbnails(of: details.episodes, around: details.content.onDeck?.id, context: context)
        await withTaskGroup { group in
            group.addTask { await backdrop.preload(services: services) }
            if context.settings?.interface.showsTitleLogo ?? true {
                group.addTask { await MediaHeroTextView.preloadLogo(for: media, services: services) }
            }
            for path in thumbnails {
                group.addTask { _ = await MediaCardCell.image(path: path, context: context) }
            }
            if media.type == .movie {
                let context = MediaCardCell.Context(
                    style: castStyle, services: services, settings: context.settings, scale: context.scale,
                )
                for path in details.content.cast.prefix(shownCast).compactMap(\.thumbPath) {
                    group.addTask { _ = await MediaCardCell.image(path: path, context: context) }
                }
            }
        }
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
        let paths = openingThumbnails(of: episodes, around: anchorID, context: context)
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

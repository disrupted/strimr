/// What the page of a show loads first, fetched before it opens.
struct PreparedShow {
    let content: MediaDetailContent
    let seasonID: String?
    let episodes: [MediaItem]

    static func load(_ series: MediaItem, services: MediaServices) async throws -> PreparedShow {
        let content = try await services.detail.details(for: series)
        let seasonID = MediaDetailViewModel.preferredSeasonID(
            in: content.seasons, selected: nil, onDeck: content.onDeck, prefersOnDeckSeason: false,
        )
        guard let season = content.seasons.first(where: { $0.id == seasonID }) else {
            return PreparedShow(content: content, seasonID: nil, episodes: [])
        }
        let episodes = try await services.detail.episodes(for: season, seriesID: series.id)
        return PreparedShow(content: content, seasonID: seasonID, episodes: episodes)
    }
}

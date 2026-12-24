/// What the page of a film or show loads first, fetched before it opens.
struct PreparedDetails {
    let content: MediaDetailContent
    var seasonID: String?
    var episodes: [MediaItem] = []

    static func load(_ media: MediaItem, services: MediaServices) async throws -> PreparedDetails {
        let content = try await services.detail.details(for: media)
        let seasonID = MediaDetailViewModel.preferredSeasonID(
            in: content.seasons, selected: nil, onDeck: content.onDeck, prefersOnDeckSeason: false,
        )
        guard media.type == .series, let season = content.seasons.first(where: { $0.id == seasonID }) else {
            return PreparedDetails(content: content)
        }
        let episodes = try await services.detail.episodes(for: season, seriesID: media.id)
        return PreparedDetails(content: content, seasonID: seasonID, episodes: episodes)
    }
}

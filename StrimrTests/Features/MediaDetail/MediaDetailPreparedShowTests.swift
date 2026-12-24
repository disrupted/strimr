@testable import Strimr
import Testing

@MainActor
struct MediaDetailPreparedShowTests {
    private final class DetailService: FakeMediaService {
        var detailRequests = 0
        var episodeRequests = 0
        var content: MediaDetailContent?
        var listed: [MediaItem] = []

        override func details(for media: MediaItem) async throws -> MediaDetailContent {
            detailRequests += 1
            guard let content else { return try await super.details(for: media) }
            return content
        }

        override func episodes(for _: MediaItem, seriesID _: String?) async throws -> [MediaItem] {
            episodeRequests += 1
            return listed
        }
    }

    private let server = ServerIdentity(provider: .jellyfin, id: "server-1")

    private var series: MediaItem {
        MediaItem.make(id: "series", server: server, type: .series)
    }

    private var content: MediaDetailContent {
        MediaDetailContent(
            media: series, parentSeries: nil, onDeck: episode("e2"),
            seasons: [MediaItem.make(id: "s1", server: server, type: .season)],
            episodes: [], cast: [], relatedHubs: [],
        )
    }

    private func episode(_ id: String) -> MediaItem {
        MediaItem.make(id: id, server: server, type: .episode)
    }

    @Test func `a prepared show opens without asking the server for it`() async throws {
        let service = DetailService()
        let prepared = PreparedShow(content: content, seasonID: "s1", episodes: [episode("e1"), episode("e2")])
        let viewModel = try MediaDetailViewModel(
            media: #require(PlayableMediaItem(mediaItem: series)),
            services: .fake(service, server: server),
            takePreparedShow: { prepared },
        )

        await viewModel.loadDetails()

        #expect(service.detailRequests == 0)
        #expect(service.episodeRequests == 0)
        #expect(viewModel.selectedSeasonId == "s1")
        #expect(viewModel.episodes.map(\.id) == ["e1", "e2"])
        #expect(viewModel.onDeckItem?.id == "e2")
    }

    @Test func `a page built with a prepared show keeps its content while it loads the rest`() async throws {
        let service = DetailService()
        let prepared = PreparedShow(content: content, seasonID: "s1", episodes: [episode("e1"), episode("e2")])
        let viewModel = try MediaDetailViewModel(
            media: #require(PlayableMediaItem(mediaItem: series)),
            services: .fake(service, server: server),
            preparedShow: prepared,
            takePreparedShow: { prepared },
        )

        #expect(viewModel.episodes.map(\.id) == ["e1", "e2"])
        #expect(viewModel.isNextEpisodeKnown)

        await viewModel.loadDetailsIfNeeded()

        #expect(service.detailRequests == 0)
        #expect(service.episodeRequests == 0)
        #expect(viewModel.episodes.map(\.id) == ["e1", "e2"])
        #expect(viewModel.selectedSeasonId == "s1")
    }

    @Test func `a prepared show that got outdated is loaded again`() async throws {
        let service = DetailService()
        service.content = content
        service.listed = [episode("e1"), episode("e2"), episode("e3")]
        let viewModel = try MediaDetailViewModel(
            media: #require(PlayableMediaItem(mediaItem: series)),
            services: .fake(service, server: server),
            preparedShow: PreparedShow(content: content, seasonID: "s1", episodes: [episode("e1")]),
            takePreparedShow: { nil },
        )

        await viewModel.loadDetailsIfNeeded()

        #expect(service.detailRequests == 1)
        #expect(viewModel.episodes.count == 3)
    }

    @Test func `a show that was not prepared loads as before`() async throws {
        let service = DetailService()
        service.content = content
        service.listed = [episode("e1")]
        let viewModel = try MediaDetailViewModel(
            media: #require(PlayableMediaItem(mediaItem: series)),
            services: .fake(service, server: server),
            takePreparedShow: { nil },
        )

        await viewModel.loadDetails()

        #expect(service.detailRequests == 1)
        #expect(service.episodeRequests == 1)
        #expect(viewModel.episodes.map(\.id) == ["e1"])
    }

    @Test func `a refresh asks the server`() async throws {
        let service = DetailService()
        service.content = content
        service.listed = [episode("e1"), episode("e2"), episode("e3")]
        let prepared = PreparedShow(content: content, seasonID: "s1", episodes: [episode("e1")])
        let viewModel = try MediaDetailViewModel(
            media: #require(PlayableMediaItem(mediaItem: series)),
            services: .fake(service, server: server),
            takePreparedShow: { prepared },
        )

        await viewModel.loadDetails()
        await viewModel.refreshSilently()

        #expect(service.detailRequests == 1)
        #expect(viewModel.episodes.count == 3)
    }
}

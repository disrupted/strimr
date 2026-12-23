@testable import Strimr
import Testing

@MainActor
struct MediaDetailEpisodeAfterPlaybackTests {
    private let server = ServerIdentity(provider: .jellyfin, id: "server-1")

    @Test func `stays on an episode that is not finished`() {
        #expect(shown(after: "e2", in: [episode("e1"), episode("e2", viewOffset: 600), episode("e3")]) == "e2")
    }

    @Test func `stays on a rewatched episode in progress`() {
        let episodes = [episode("e1", viewOffset: 600, viewCount: 1), episode("e2")]

        #expect(shown(after: "e1", in: episodes) == "e1")
    }

    @Test func `moves past every finished episode`() {
        let episodes = [episode("e1"), episode("e2", viewCount: 1), episode("e3", viewCount: 1), episode("e4")]

        #expect(shown(after: "e2", in: episodes) == "e4")
    }

    @Test func `shows none once the rest of the season is finished`() {
        #expect(shown(after: "e2", in: [episode("e1"), episode("e2", viewCount: 1)]) == nil)
    }

    private func shown(after id: String, in episodes: [MediaItem]) -> String? {
        MediaDetailViewModel.episodeAfterPlayback(of: id, in: episodes)
    }

    private func episode(_ id: String, viewOffset: Double? = nil, viewCount: Int? = nil) -> MediaItem {
        MediaItem.make(id: id, server: server, type: .episode, viewOffset: viewOffset, viewCount: viewCount)
    }
}

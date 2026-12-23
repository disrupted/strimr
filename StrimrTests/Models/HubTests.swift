@testable import Strimr
import Testing

@MainActor
struct HubTests {
    @Test func `recognizes the continue watching row of a library`() {
        #expect(hub("movie.inprogress.1").isContinueWatching)
        #expect(hub("tv.inprogress.2").isContinueWatching)
        #expect(!hub("tv.ondeck.2").isContinueWatching)
        #expect(!hub("movie.recentlyadded.1").isContinueWatching)
    }

    @Test func `removes one item`() {
        let items = ["a", "b"].map { MediaDisplayItem.playable(.make(id: $0, server: server, type: .movie)) }

        let remaining = hub("movie.inprogress.1", items: items).removingItem(id: "a")

        #expect(remaining.items.map(\.id) == ["b"])
        #expect(remaining.size == 1)
    }

    private let server = ServerIdentity(provider: .plex, id: "plex-a")

    private func hub(_ id: String, items: [MediaDisplayItem] = []) -> Hub {
        Hub(id: id, key: "", hubKey: nil, title: "", size: items.count, more: false, items: items)
    }
}

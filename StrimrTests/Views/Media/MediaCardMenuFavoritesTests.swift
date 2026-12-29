@testable import Strimr
import Testing

@MainActor
struct MediaCardMenuFavoritesTests {
    private let item = MediaItem.make(id: "movie-1", server: ServerIdentity(provider: .jellyfin, id: "server-1"))

    private func entries(hidesFavorites: Bool) -> [MediaCardMenuEntry] {
        var environment = MediaCardMenuEnvironment()
        environment.hidesFavorites = hidesFavorites
        return MediaCardMenuController().entries(for: item, services: .fake(), in: environment)
    }

    @Test func `hiding favorites removes only the favorite entry`() {
        let all = entries(hidesFavorites: false)

        #expect(all.contains(.action(.addFavorite)))
        #expect(entries(hidesFavorites: true) == all.filter { $0 != .action(.addFavorite) })
    }
}

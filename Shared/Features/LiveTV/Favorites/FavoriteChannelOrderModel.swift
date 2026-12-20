import Foundation
import Observation

@MainActor
@Observable
final class FavoriteChannelOrderModel {
    private(set) var favorites: [LiveTVChannel]
    private let store: LiveTVStore
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(store: LiveTVStore) {
        self.store = store
        favorites = store.favoriteChannels
    }

    func canMove(_ index: Int, by offset: Int) -> Bool {
        favorites.indices.contains(index) && favorites.indices.contains(index + offset)
    }

    func move(_ index: Int, by offset: Int) {
        guard canMove(index, by: offset) else { return }
        let channel = favorites.remove(at: index)
        favorites.insert(channel, at: index + offset)
        save(favorites)
    }

    func move(channelID: LiveTVChannelIdentity, by offset: Int) {
        guard let index = favorites.firstIndex(where: { $0.id == channelID }) else { return }
        move(index, by: offset)
    }

    /// Sends only the last order of a burst of moves, and never while an earlier request can still finish after it.
    private func save(_ reordered: [LiveTVChannel]) {
        let previous = saveTask
        previous?.cancel()
        saveTask = Task { [weak self, store] in
            await previous?.value
            do {
                try await Task.sleep(for: .milliseconds(400))
                try await store.reorderFavorites(reordered)
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                LiveTVErrorReporting.capture(error)
                self?.favorites = store.favoriteChannels
            }
        }
    }
}

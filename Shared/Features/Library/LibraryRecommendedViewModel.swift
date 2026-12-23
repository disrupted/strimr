import Foundation
import Observation

@MainActor
@Observable
final class LibraryRecommendedViewModel {
    let library: Library
    var hubs: [Hub] = []
    var isLoading = false
    var errorMessage: String?

    @ObservationIgnored private let service: any MediaLibraryService
    @ObservationIgnored private let settingsManager: SettingsManager
    @ObservationIgnored private var refreshGate = AutomaticRefreshGate()

    init(library: Library, services: MediaServices, settingsManager: SettingsManager) {
        self.library = library
        service = services.library
        self.settingsManager = settingsManager
    }

    var hasContent: Bool {
        hubs.contains(where: \.hasItems)
    }

    func load() async {
        guard refreshGate.startInitialLoadIfNeeded() else { return }
        await reload()
    }

    func reload() async {
        await fetchHubs(preservingExistingContent: false)
    }

    /// Reloads without clearing the rows on screen.
    func refreshSilently() async {
        await fetchHubs(preservingExistingContent: true)
    }

    func refreshIfNeeded(now: Date = Date()) async {
        guard refreshGate.shouldRefresh(now: now, isLoading: isLoading) else { return }
        await fetchHubs(preservingExistingContent: true)
    }

    /// Takes an item off Continue Watching before the server confirms it. The returned closure puts it back.
    func hideFromContinueWatching(_ item: MediaItem) -> () -> Void {
        let previous = hubs
        let remaining = hubs.map { $0.isContinueWatching ? $0.removingItem(id: item.id) : $0 }
        hubs = remaining
        return { [weak self] in
            guard let self, hubs == remaining else { return }
            hubs = previous
        }
    }

    private func fetchHubs(preservingExistingContent: Bool) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            hubs = try await service.recommended(
                in: library,
                mergesNextUp: settingsManager.interface.mergesNextUpIntoContinueWatching,
            )
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return }
            ErrorReporter.capture(error)
            handleLoadError(error.localizedDescription, preservingExistingContent: preservingExistingContent)
        }
    }

    private func resetState(error: String? = nil) {
        hubs = []
        errorMessage = error
        isLoading = false
    }

    private func handleLoadError(_ message: String, preservingExistingContent: Bool) {
        if preservingExistingContent, hasContent {
            errorMessage = nil
            isLoading = false
        } else {
            resetState(error: message)
        }
    }
}

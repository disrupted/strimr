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
        episodes = FingerprintStore.shared.episodes(ofPage: DetailPreparer.page(
            showID: showID, seasonID: openedSeasonID, services: services,
        ))
        self.background = background
    }

    /// The page keeps the colours it opened with, unless its thumbnails came late or another season is picked.
    func update(from list: [MediaItem], around anchorID: String?, isPickedSeason: Bool, context: MediaCardCell.Context)
        async
    {
        let found = await DetailPreparer.learn(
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

extension MediaItem {
    /// The show it belongs to, or itself; nil for anything else.
    var showID: String? {
        switch type {
        case .series: id
        case .season, .episode: metadataRatingKey
        default: nil
        }
    }
}

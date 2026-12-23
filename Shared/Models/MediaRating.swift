import Foundation

enum MediaRatingSource: Hashable, Codable {
    case imdb
    case rottenTomatoesCritic
    case rottenTomatoesAudience
    case tmdb
    case jellyfinCommunity
    case jellyfinCritics

    init?(imageIdentifier: String) {
        switch imageIdentifier {
        case "imdb://image.rating":
            self = .imdb
        case "rottentomatoes://image.rating.ripe", "rottentomatoes://image.rating.rotten":
            self = .rottenTomatoesCritic
        case "rottentomatoes://image.rating.upright", "rottentomatoes://image.rating.spilled":
            self = .rottenTomatoesAudience
        case "themoviedb://image.rating":
            self = .tmdb
        default:
            return nil
        }
    }

    var accessibilityName: String {
        switch self {
        case .imdb:
            String(localized: "media.rating.imdb")
        case .rottenTomatoesCritic:
            String(localized: "media.rating.rottenTomatoesCritic")
        case .rottenTomatoesAudience:
            String(localized: "media.rating.rottenTomatoesAudience")
        case .tmdb:
            String(localized: "media.rating.tmdb")
        case .jellyfinCommunity:
            String(localized: "media.rating.jellyfinCommunity")
        case .jellyfinCritics:
            String(localized: "media.rating.jellyfinCritics")
        }
    }
}

enum MediaRatingIcon: Hashable {
    case asset(String)
    case system(String)
}

struct MediaRating: Hashable, Codable {
    let source: MediaRatingSource
    let value: Double

    init?(imageIdentifier: String, value: Double) {
        guard let source = MediaRatingSource(imageIdentifier: imageIdentifier) else {
            return nil
        }

        self.source = source
        self.value = value
    }

    init(source: MediaRatingSource, value: Double) {
        self.source = source
        self.value = value
    }

    var icon: MediaRatingIcon {
        switch source {
        case .imdb:
            .asset("imdb")
        case .rottenTomatoesCritic, .jellyfinCritics:
            .asset(isRotten ? "rotten_tomatoes_critic_rotten" : "rotten_tomatoes_critic")
        case .rottenTomatoesAudience:
            .asset(isRotten ? "rotten_tomatoes_audience_spilled" : "rotten_tomatoes_audience")
        case .tmdb:
            .asset("tmdb")
        case .jellyfinCommunity:
            .system("star.fill")
        }
    }

    var formattedValue: String {
        percentage.map { "\($0)%" } ?? String(format: "%.1f", value)
    }

    /// Plex sends Rotten Tomatoes and TMDB scores in tenths, Jellyfin its critics' score as a percentage.
    private var percentage: Int? {
        switch source {
        case .rottenTomatoesCritic, .rottenTomatoesAudience, .tmdb: Int((value * 10).rounded())
        case .jellyfinCritics: Int(value.rounded())
        case .imdb, .jellyfinCommunity: nil
        }
    }

    private var isRotten: Bool {
        percentage.map { $0 < 60 } ?? false
    }

    var accessibilityLabel: String {
        "\(source.accessibilityName), \(formattedValue)"
    }
}

import Foundation
@testable import Strimr
import Testing

@MainActor
struct MediaRatingTests {
    @Test(arguments: [
        ("rottentomatoes://image.rating.ripe", 9.4, "94%", "rotten_tomatoes_critic"),
        ("rottentomatoes://image.rating.rotten", 2.9, "29%", "rotten_tomatoes_critic_rotten"),
        ("rottentomatoes://image.rating.upright", 6.0, "60%", "rotten_tomatoes_audience"),
        ("rottentomatoes://image.rating.spilled", 5.9, "59%", "rotten_tomatoes_audience_spilled"),
        ("imdb://image.rating", 4.1, "4.1", "imdb"),
        ("themoviedb://image.rating", 7.3, "73%", "tmdb"),
    ])
    func `shows good and bad plex scores`(identifier: String, value: Double, text: String, asset: String) throws {
        let rating = try #require(MediaRating(imageIdentifier: identifier, value: value))

        #expect(rating.formattedValue == text)
        #expect(rating.icon == .asset(asset))
    }

    @Test func `reads jellyfin critic scores as percentages`() {
        #expect(MediaRating(source: .jellyfinCritics, value: 88).formattedValue == "88%")
        #expect(MediaRating(source: .jellyfinCritics, value: 35).icon == .asset("rotten_tomatoes_critic_rotten"))
    }

    @Test(arguments: [
        (#""audienceRatingImage": "themoviedb://image.rating""#, MediaRatingSource.tmdb),
        (
            #""ratingImage": "rottentomatoes://image.rating.ripe", "audienceRatingImage": "rottentomatoes://image.rating.upright""#,
            .rottenTomatoesCritic,
        ),
        (#""studio": "None""#, .imdb),
    ])
    func `picks the ratings source of the plex library`(fields: String, source: MediaRatingSource) throws {
        let json = #"""
        {
            "ratingKey": "1", "key": "/library/metadata/1", "type": "movie", "title": "Movie", \#(fields),
            "Rating": [
                { "image": "imdb://image.rating", "value": 9.1, "type": "audience" },
                { "image": "rottentomatoes://image.rating.ripe", "value": 9.4, "type": "critic" },
                { "image": "themoviedb://image.rating", "value": 8.5, "type": "audience" }
            ]
        }
        """#
        let item = try MediaItem(plexItem: JSONDecoder().decode(PlexItem.self, from: Data(json.utf8)))

        #expect(item.mainRating?.source == source)
        #expect(item.ratings.count == 3)
    }
}

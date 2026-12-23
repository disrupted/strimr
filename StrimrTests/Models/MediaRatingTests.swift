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
}
